import AVFoundation
import Foundation
import OpenInkCore

/// A part being recorded, kept outside the note until it is finished
/// (decision 0031). The microphone writes uncompressed 16-bit PCM into a
/// CAF file, whose samples stay readable up to the last byte written even if
/// the app is terminated mid-recording; `pending.json` says which note it
/// belongs to. A finished (or recovered) part is encoded to AAC and moved
/// into the note.
struct PendingRecording: Codable, Sendable, Equatable {
    var id: UUID
    var noteID: UUID
    var start: Date
    /// Written by a debug run: may be recovered into whichever note a later
    /// debug run opens (sample libraries get new ids each launch).
    var debugOrphan: Bool?
    /// When the launch sweep attached it to its note without an editor. The
    /// part is kept a while longer in case an editor that had the note open
    /// saves over it; the next sweep removes it once the note keeps it.
    var attachedAt: Date?
}

enum PendingRecordings {
    enum Failure: Error { case notCAF, noAudio, unsupported(String) }

    /// Parts being encoded into a note right now, by an editor or the launch sweep.
    @MainActor static var claimed: Set<UUID> = []
    /// Parts a recorder is writing now.
    @MainActor static var recording: Set<UUID> = []

    /// AAC bit rate: mono speech at 32 kbit/s, about 14 MB an hour (0031).
    static let bitRate = 32_000

    /// Sample rate of recorded PCM and of the AAC made from it.
    static let sampleRate: Double = 32_000

    /// What the microphone records: 16-bit little-endian PCM, mono.
    static let pcmSettings: [String: any Sendable] = [
        AVFormatIDKey: kAudioFormatLinearPCM,
        AVSampleRateKey: sampleRate,
        AVNumberOfChannelsKey: 1,
        AVLinearPCMBitDepthKey: 16,
        AVLinearPCMIsFloatKey: false,
        AVLinearPCMIsBigEndianKey: false,
        AVLinearPCMIsNonInterleaved: false,
    ]

    static var root: URL {
        URL.applicationSupportDirectory.appending(path: "PendingRecordings", directoryHint: .isDirectory)
    }

    static func directory(_ id: UUID) -> URL { root.appending(path: id.uuidString, directoryHint: .isDirectory) }
    static func audioURL(_ id: UUID) -> URL { directory(id).appending(path: "audio.caf") }
    private static func infoURL(_ id: UUID) -> URL { directory(id).appending(path: "pending.json") }

    /// Records that `pending` is starting; returns where to write its audio.
    static func begin(_ pending: PendingRecording) throws -> URL {
        try FileManager.default.createDirectory(at: directory(pending.id), withIntermediateDirectories: true)
        try JSONEncoder().encode(pending).write(to: infoURL(pending.id), options: .atomic)
        return audioURL(pending.id)
    }

    static func all() -> [PendingRecording] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return folders.compactMap { folder in
            guard let id = UUID(uuidString: folder.lastPathComponent),
                  let data = try? Data(contentsOf: infoURL(id)) else { return nil }
            return try? JSONDecoder().decode(PendingRecording.self, from: data)
        }
        .sorted { $0.start < $1.start }
    }

    static func remove(_ id: UUID) {
        try? FileManager.default.removeItem(at: directory(id))
    }

    /// Encodes the part's PCM to AAC at `m4a`, reading the CAF up to its last
    /// whole sample even when it was never closed. Returns the length in seconds.
    nonisolated static func encode(_ caf: URL, to m4a: URL) throws -> TimeInterval {
        let layout = try readLayout(caf)
        guard layout.frames > 0 else { throw Failure.noAudio }
        try? FileManager.default.removeItem(at: m4a)
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: layout.rate,
                                       AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: bitRate]
        let format = AVAudioFormat(standardFormatWithSampleRate: layout.rate, channels: 1)!
        let handle = try FileHandle(forReadingFrom: caf)
        defer { try? handle.close() }
        try handle.seek(toOffset: layout.dataOffset)
        let chunkFrames = Int(layout.rate)   // one second at a time
        var remaining = layout.frames
        var written = 0
        do {
            let file = try AVAudioFile(forWriting: m4a, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
            while remaining > 0 {
                let frames = min(chunkFrames, remaining)
                guard let data = try handle.read(upToCount: frames * layout.bytesPerFrame), !data.isEmpty else { break }
                let got = data.count / layout.bytesPerFrame
                guard got > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(got)) else { break }
                buffer.frameLength = AVAudioFrameCount(got)
                let out = buffer.floatChannelData![0]
                data.withUnsafeBytes { raw in
                    for i in 0..<got {
                        let o = i * layout.bytesPerFrame   // first channel
                        if layout.float {
                            let bits = raw.loadUnaligned(fromByteOffset: o, as: UInt32.self)
                            out[i] = Float(bitPattern: layout.littleEndian ? UInt32(littleEndian: bits) : UInt32(bigEndian: bits))
                        } else {
                            let bits = raw.loadUnaligned(fromByteOffset: o, as: UInt16.self)
                            let value = Int16(bitPattern: layout.littleEndian ? UInt16(littleEndian: bits) : UInt16(bigEndian: bits))
                            out[i] = Float(value) / 32_768
                        }
                    }
                }
                try file.write(from: buffer)
                written += got
                remaining -= got
            }
            file.close()
        }
        guard written > 0 else { throw Failure.noAudio }
        return Double(written) / layout.rate
    }

    struct Layout: Sendable {
        var rate: Double
        var float: Bool
        var littleEndian: Bool
        var bytesPerFrame: Int
        var dataOffset: UInt64
        var frames: Int
    }

    /// Reads a CAF file's chunk headers. The data chunk's size may be -1 or
    /// out of date in a file that was never closed: then the samples run to
    /// the end of the file.
    nonisolated static func readLayout(_ url: URL) throws -> Layout {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let fileSize = try handle.seekToEnd()
        try handle.seek(toOffset: 0)
        guard let header = try handle.read(upToCount: 8), header.count == 8, header.prefix(4) == Data("caff".utf8) else { throw Failure.notCAF }
        var offset: UInt64 = 8
        var description: (rate: Double, float: Bool, littleEndian: Bool, bytesPerFrame: Int, channels: Int)?
        func bigEndian<T: FixedWidthInteger>(_ data: Data, _ at: Int, _: T.Type) -> T {
            data.withUnsafeBytes { T(bigEndian: $0.loadUnaligned(fromByteOffset: at, as: T.self)) }
        }
        while offset + 12 <= fileSize {
            try handle.seek(toOffset: offset)
            guard let chunk = try handle.read(upToCount: 12), chunk.count == 12 else { break }
            let type = String(decoding: chunk.prefix(4), as: UTF8.self)
            let size = bigEndian(chunk, 4, Int64.self)
            let body = offset + 12
            if type == "desc" {
                guard let d = try handle.read(upToCount: 32), d.count == 32 else { throw Failure.notCAF }
                let rate = Double(bitPattern: bigEndian(d, 0, UInt64.self))
                let formatID = bigEndian(d, 8, UInt32.self)
                let flags = bigEndian(d, 12, UInt32.self)
                let bytesPerPacket = Int(bigEndian(d, 16, UInt32.self))
                let channels = Int(bigEndian(d, 24, UInt32.self))
                let bits = Int(bigEndian(d, 28, UInt32.self))
                guard formatID == kAudioFormatLinearPCM else { throw Failure.unsupported("format \(formatID)") }
                let float = flags & 1 != 0
                guard (float && bits == 32) || (!float && bits == 16), channels >= 1, bytesPerPacket == bits / 8 * channels else {
                    throw Failure.unsupported("\(bits) bit, \(channels) channel(s)")
                }
                description = (rate, float, flags & 2 != 0, bytesPerPacket, channels)
            } else if type == "data" {
                guard let description else { throw Failure.notCAF }
                // The data chunk starts with a 4-byte edit count.
                let start = body + 4
                let available = fileSize > start ? fileSize - start : 0
                let length = size < 4 || UInt64(size - 4) > available ? available : UInt64(size - 4)
                return Layout(rate: description.rate, float: description.float, littleEndian: description.littleEndian,
                              bytesPerFrame: description.bytesPerFrame, dataOffset: start,
                              frames: Int(length) / description.bytesPerFrame)
            }
            guard size >= 0 else { break }
            offset = body + UInt64(size)
        }
        throw Failure.noAudio
    }
}
