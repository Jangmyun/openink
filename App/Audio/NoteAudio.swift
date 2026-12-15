import AVFoundation
import Foundation
import Observation
import OpenInkCore
import PencilKit
import UIKit

/// Recording, playback and ink sync for one open note (decision 0031).
/// During playback the ink written in the last few seconds up to the
/// playhead is highlighted by an overlay above the canvas; all other ink
/// shows as drawn, and the drawing itself is never changed.
@Observable @MainActor
final class NoteAudio {
    let recorder = AudioRecorder()
    @ObservationIgnored weak var document: NoteDocument? {
        didSet { recorder.noteID = document?.note.id }
    }
    @ObservationIgnored weak var tools: ToolController?
    var canvas: PKCanvasView? { tools?.canvas }

    /// The player panel is open.
    var showsPanel = false
    /// Taps on the canvas pick a stroke and play from when it was written.
    var jumpsFromInk = false {
        didSet { if jumpsFromInk { syncInk() } }
    }
    private(set) var selected: UUID?
    private(set) var isPlaying = false
    private(set) var time: TimeInterval = 0
    var rate: Float = 1 {
        didSet { player?.rate = rate }
    }
    /// The editor is closing: a recording that ends now is kept, but
    /// dictation waits until the note is opened again (a closed document
    /// must not save over another editor's).
    @ObservationIgnored var isClosing = false
    /// Dictate each part when it ends (debug checks turn it off: no prompts).
    @ObservationIgnored var autoTranscribe = true
    /// Recordings being transcribed.
    private(set) var transcribing: Set<UUID> = []
    /// Why there's no transcript (shown once per session).
    private(set) var dictationNote: String?

    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var ticker: Task<Void, Never>?
    /// What the overlay shows now, so it is redrawn only when it changes.
    @ObservationIgnored private var shown: (version: Int, recording: UUID, recent: Int, upcoming: Int)?
    /// The canvas's strokes and their timeline for the selected recording,
    /// rebuilt only when the drawing or the recording changes.
    @ObservationIgnored private var timeline: (version: Int, recording: UUID, strokes: [PKStroke], timeline: AudioSync.Timeline)?

    static let rates: [Float] = [1, 1.5, 2]
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init() {
        recorder.onFinish = { [weak self] pending in self?.finished(pending) }
        // A call, Siri, another app or unplugged headphones pause playback.
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let began = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
            MainActor.assumeIsolated { if began, self?.isPlaying == true { self?.pause() } }
        })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            MainActor.assumeIsolated {
                if reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue, self?.isPlaying == true { self?.pause() }
            }
        })
    }

    isolated deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    var recordings: [Recording] { document?.recordings ?? [] }
    var current: Recording? { recordings.first { $0.id == selected } }

    // MARK: Recording

    /// A part ended. While the editor closes it stays pending and is added
    /// when the note opens again (a closed document must not save).
    private func finished(_ pending: PendingRecording) {
        guard !isClosing else { return }
        Task { await add(pending, transcribe: true) }
    }

    /// Encodes a pending part to AAC and adds it to the note.
    @discardableResult
    func add(_ pending: PendingRecording, transcribe: Bool) async -> Recording? {
        guard let document, document.note.id == pending.noteID, !PendingRecordings.claimed.contains(pending.id) else { return nil }
        PendingRecordings.claimed.insert(pending.id)
        defer { PendingRecordings.claimed.remove(pending.id) }
        let caf = PendingRecordings.audioURL(pending.id)
        let m4a = URL.temporaryDirectory.appending(path: Recording.fileNames(for: pending.id).audio)
        let result = await Task.detached(priority: .userInitiated) { Result { try PendingRecordings.encode(caf, to: m4a) } }.value
        // Closed meanwhile: it stays pending for the next open.
        guard !isClosing, document === self.document else { return nil }
        switch result {
        case .success(let duration):
            let recording = Recording(id: pending.id, file: Recording.fileNames(for: pending.id).audio,
                                      start: pending.start, duration: duration)
            do {
                try document.addRecording(recording, audio: m4a)
            } catch {
                recorder.problem = error.localizedDescription
                return nil
            }
            // The part goes only once a note on disk lists it. Otherwise it is
            // kept, marked attached: a later save, the next open or the
            // launch sweep adds it again.
            // Deleted meanwhile: the part goes too, or the next open would add it back.
            if await document.savedNoteLists(recording.id) || !document.recordings.contains(where: { $0.id == recording.id }) {
                PendingRecordings.remove(pending.id)
            } else {
                var marked = pending
                marked.attachedAt = Date()
                _ = try? PendingRecordings.begin(marked)
            }
            if transcribe, autoTranscribe { Task { await self.transcribe(recording) } }
            return recording
        case .failure(PendingRecordings.Failure.noAudio):
            PendingRecordings.remove(pending.id)
            return nil
        case .failure(let error):
            recorder.problem = String(localized: "녹음을 저장할 수 없습니다.") + " " + error.localizedDescription
            return nil
        }
    }

    /// Adds parts of this note that were never finished: the app was
    /// terminated while recording, or the note closed as a part ended.
    @discardableResult
    func recoverPending() async -> [Recording] {
        guard let id = document?.note.id else { return [] }
        var recovered: [Recording] = []
        let listed = Set(recordings.map(\.id))
        for pending in PendingRecordings.all() where pending.noteID == id && pending.id != recorder.currentPartID {
            // A part kept after it was attached (by the launch sweep, or after a save that
            // wasn't confirmed) that the note on disk lists is safe in the note now: it goes.
            // Kept, it would add the recording back if another device deletes it later.
            if pending.attachedAt != nil, listed.contains(pending.id) {
                if let document, await document.savedNoteLists(pending.id) { PendingRecordings.remove(pending.id) }
                continue
            }
            // The editor that just closed on this note may still be encoding it
            // (it then leaves it pending): wait for it to let go.
            while PendingRecordings.claimed.contains(pending.id), !isClosing, document?.note.id == id {
                try? await Task.sleep(for: .milliseconds(100))
            }
            // It may have been saved and let go meanwhile.
            guard FileManager.default.fileExists(atPath: PendingRecordings.audioURL(pending.id).path(percentEncoded: false)) else { continue }
            if let recording = await add(pending, transcribe: false) { recovered.append(recording) }
        }
        return recovered
    }

    /// Dictation after a recording ends; the transcript is stored next to the audio.
    func transcribe(_ recording: Recording) async {
        guard let document, !transcribing.contains(recording.id) else { return }
        guard await Dictation.requestAuthorization() else {
            dictationNote = String(localized: "음성 인식이 허용되지 않아 받아쓰기를 하지 않았습니다.")
            return
        }
        transcribing.insert(recording.id)
        defer { transcribing.remove(recording.id) }
        let result = await Dictation.transcribe(document.recordingURL(recording))
        guard !isClosing else { return }
        switch result {
        case .success(let transcript):
            try? document.setTranscript(transcript, for: recording.id)
        case .failure(.unavailable):
            dictationNote = String(localized: "이 기기에서는 이 언어의 받아쓰기를 기기 안에서 할 수 없습니다.")
        case .failure(.notAuthorized):
            dictationNote = String(localized: "음성 인식이 허용되지 않아 받아쓰기를 하지 않았습니다.")
        case .failure(.failed(let message)):
            dictationNote = message
        }
    }

    // MARK: Playback

    func select(_ id: UUID) {
        guard id != selected else { return }
        stopPlayer()
        selected = id
        time = 0
        guard let recording = current, let document else { return }
        player = try? AVAudioPlayer(contentsOf: document.recordingURL(recording))
        player?.enableRate = true
        player?.rate = rate
        player?.prepareToPlay()
        syncInk()
    }

    var duration: TimeInterval { player?.duration ?? current?.duration ?? 0 }
    var fileIsMissing: Bool { selected != nil && player == nil }

    func togglePlay() {
        isPlaying ? pause() : play()
    }

    func play() {
        if selected == nil, let first = recordings.last { select(first.id) }
        // Not while recording: the session belongs to the recorder then.
        guard let player, recorder.state == .idle else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        if player.currentTime >= player.duration - 0.05 { player.currentTime = 0 }
        player.rate = rate
        player.play()
        isPlaying = true
        startTicking()
    }

    func pause() {
        player?.pause()
        isPlaying = false
        ticker?.cancel()
        ticker = nil
        tick()
    }

    func seek(to seconds: TimeInterval) {
        guard let player else { return }
        player.currentTime = min(max(seconds, 0), player.duration)
        tick(force: true)
    }

    /// Ends playback and clears the ink overlay (closing the panel).
    func close() {
        stopPlayer()
        selected = nil
        jumpsFromInk = false
        showsPanel = false
        syncInk()
    }

    private func stopPlayer() {
        player?.stop()
        player = nil
        isPlaying = false
        ticker?.cancel()
        ticker = nil
    }

    private func startTicking() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.tick()
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    /// When the ink overlay last followed the playhead.
    @ObservationIgnored private var lastSync: Date = .distantPast

    /// Updates the time 10× a second and the ink 4× a second (or now, after a seek).
    private func tick(force: Bool = false) {
        guard let player else { return }
        time = player.currentTime
        if isPlaying, !player.isPlaying {
            isPlaying = false
            ticker?.cancel()
            ticker = nil
        }
        guard force || !isPlaying || Date().timeIntervalSince(lastSync) >= 0.25 else { return }
        lastSync = Date()
        syncInk()
    }

    // MARK: Ink

    private var overlay: AudioInkLayerView? {
        (canvas?.superview as? CanvasContainerView)?.audioLayer
    }

    /// Highlights the ink written just before the playhead.
    func syncInk() {
        #if DEBUG
        let started = CACurrentMediaTime()
        defer { syncTimes.append((CACurrentMediaTime() - started) * 1000) }
        #endif
        guard let overlay, let canvas else { return }
        guard let recording = current else {
            if shown != nil || overlay.isShowing { overlay.show(highlighted: []) }
            shown = nil
            return
        }
        let version = document?.drawingVersion ?? 0
        if timeline?.version != version || timeline?.recording != recording.id {
            let strokes = canvas.drawing.strokes
            timeline = (version, recording.id, strokes,
                        AudioSync.Timeline(dates: strokes.map(\.path.creationDate), recording: recording))
        }
        guard let timeline else { return }
        let split = timeline.timeline.split(at: time)
        guard shown?.version != version || shown?.recording != recording.id
                || shown?.recent != split.recent || shown?.upcoming != split.upcoming else { return }
        shown = (version, recording.id, split.recent, split.upcoming)
        let order = timeline.timeline.order
        let recent = order[split.recent..<split.upcoming].map { timeline.strokes[$0] }
        // The drawings are made with the picture, off the main thread.
        overlay.show(highlighted: recent)
    }

    #if DEBUG
    /// Milliseconds per `syncInk` (debug checks).
    @ObservationIgnored var syncTimes: [Double] = []
    #endif

    /// Counts of faded and tinted strokes on screen (for checks).
    var overlayCounts: (upcoming: Int, recent: Int) {
        guard let shown, let timeline else { return (0, 0) }
        return (timeline.timeline.order.count - shown.upcoming, shown.upcoming - shown.recent)
    }

    /// Plays from when the stroke nearest `point` (canvas points) was drawn.
    /// Returns false when no stroke there belongs to a recording.
    @discardableResult
    func jump(at point: CGPoint) -> Bool {
        guard let canvas else { return false }
        let tolerance: CGFloat = 16 / max(canvas.zoomScale, 0.1)
        var best: (distance: CGFloat, date: Date)?
        for stroke in canvas.drawing.strokes where stroke.renderBounds.insetBy(dx: -tolerance, dy: -tolerance).contains(point) {
            for p in stroke.path {
                let location = p.location.applying(stroke.transform)
                let distance = hypot(location.x - point.x, location.y - point.y)
                if distance <= tolerance, distance < best?.distance ?? .infinity {
                    best = (distance, stroke.path.creationDate.addingTimeInterval(p.timeOffset))
                }
            }
        }
        guard let date = best?.date, let target = AudioSync.seekTarget(for: date, in: recordings) else { return false }
        select(target.recording)
        seek(to: target.time)
        if !isPlaying { play() }
        return true
    }
}

/// Above the ink: highlights the ink being "played" (written in the last few
/// seconds up to the playhead) with the accent color and a soft glow. Other
/// ink is left exactly as drawn. Takes no touches.
///
/// Rendering ink can take a while on a dense note, so it
/// happens off the main thread, for a region a little larger than the
/// screen, into a layer that scrolling only moves. The previous picture
/// stays up until the next one is ready; renders never pile up (only the
/// latest request runs).
final class AudioInkLayerView: UIView {
    private var highlighted: [PKStroke] = []
    private var contentOffset: CGPoint = .zero
    private var zoomScale: CGFloat = 1
    private let imageLayer = CALayer()
    /// Bumped by every change of what to show.
    private var generation = 0
    /// The region, scale and generation of the picture shown.
    private var shown: (region: CGRect, scale: CGFloat, generation: Int)?
    private var rendering = false
    private var renderAgain = false
    /// Paper color, set with the sheet.
    var paperColor: UIColor = .white {
        didSet { if paperColor != oldValue { changed() } }
    }
    var inkStyle: UIUserInterfaceStyle = .light {
        didSet { if inkStyle != oldValue { changed() } }
    }
    #if DEBUG
    /// Milliseconds per render, off the main thread (debug checks).
    var renderTimes: [Double] = []
    #endif

    var isShowing: Bool { !highlighted.isEmpty }
    /// The picture shown matches the latest state (debug checks).
    var isUpToDate: Bool { !isShowing || (!rendering && shown?.generation == generation) }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = false
        backgroundColor = .clear
        imageLayer.contentsGravity = .resize
        layer.addSublayer(imageLayer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show(highlighted: [PKStroke]) {
        self.highlighted = highlighted
        changed()
    }

    private func changed() {
        generation += 1
        if isShowing {
            requestRender()
        } else {
            imageLayer.contents = nil
            shown = nil
        }
    }

    func follow(contentOffset: CGPoint, zoomScale: CGFloat) {
        self.contentOffset = contentOffset
        self.zoomScale = zoomScale
        guard isShowing else { return }
        reposition()
        if let shown, shown.scale == scale, shown.region.contains(visible) { return }
        requestRender()
    }

    private var visible: CGRect {
        CGRect(x: contentOffset.x / zoomScale, y: contentOffset.y / zoomScale,
               width: bounds.width / zoomScale, height: bounds.height / zoomScale)
    }

    private var scale: CGFloat { zoomScale * (window?.screen.scale ?? 2) }

    private func reposition() {
        guard let shown, zoomScale > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.frame = CGRect(x: shown.region.minX * zoomScale - contentOffset.x, y: shown.region.minY * zoomScale - contentOffset.y,
                                  width: shown.region.width * zoomScale, height: shown.region.height * zoomScale)
        CATransaction.commit()
    }

    private func requestRender() {
        guard zoomScale > 0, bounds.width > 0 else { return }
        guard !rendering else {
            renderAgain = true
            return
        }
        rendering = true
        let visible = visible
        let region = visible.insetBy(dx: -visible.width * 0.2, dy: -visible.height * 0.2)
        let scale = scale, generation = generation
        let strokes = highlighted, tint = tintColor ?? .systemBlue, style = inkStyle
        Task.detached(priority: .userInitiated) { [weak self] in
            let started = CACurrentMediaTime()
            let image = Self.render(strokes, region: region, scale: scale,
                                    tint: tint, style: style)
            let milliseconds = (CACurrentMediaTime() - started) * 1000
            await self?.rendered(image, region: region, scale: scale, generation: generation, milliseconds: milliseconds)
        }
    }

    private func rendered(_ image: CGImage?, region: CGRect, scale: CGFloat, generation: Int, milliseconds: Double) {
        rendering = false
        #if DEBUG
        renderTimes.append(milliseconds)
        #endif
        if isShowing {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            imageLayer.contents = image
            CATransaction.commit()
            shown = (region, scale, generation)
            reposition()
        }
        let stale = generation != self.generation || scale != self.scale || !region.contains(visible)
        if isShowing, renderAgain || stale {
            renderAgain = false
            requestRender()
        }
    }

    nonisolated private static func render(_ strokes: [PKStroke], region: CGRect, scale: CGFloat,
                                           tint: UIColor, style: UIUserInterfaceStyle) -> CGImage? {
        let drawing = PKDrawing(strokes: strokes)
        guard drawing.bounds.intersects(region) else { return nil }
        var ink: UIImage?
        UITraitCollection(userInterfaceStyle: style).performAsCurrent { ink = drawing.image(from: region, scale: scale) }
        guard let ink else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        let bounds = CGRect(origin: .zero, size: region.size)
        return UIGraphicsImageRenderer(size: region.size, format: format).image { renderer in
            let context = renderer.cgContext
            // The strokes in the accent color, with a soft glow around them.
            // Shadow blur is in pixels, not points.
            context.setShadow(offset: .zero, blur: 6 * scale, color: tint.withAlphaComponent(0.7).cgColor)
            context.setAlpha(0.9)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            ink.draw(in: bounds)
            context.setBlendMode(.sourceIn)
            tint.setFill()
            context.fill(bounds)
            context.endTransparencyLayer()
        }.cgImage
    }
}
