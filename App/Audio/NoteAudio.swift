import AVFoundation
import Foundation
import Observation
import OpenInkCore
import PencilKit
import UIKit

/// Recording, playback and ink sync for one open note (decision 0031).
/// During playback the ink drawn after the playhead is faded and the ink of
/// the last few seconds tinted, by an overlay above the canvas; the drawing
/// itself is never changed.
@Observable @MainActor
final class NoteAudio {
    let recorder = AudioRecorder()
    @ObservationIgnored weak var document: NoteDocument?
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
    /// Recordings being transcribed.
    private(set) var transcribing: Set<UUID> = []
    /// Why there's no transcript (shown once per session).
    private(set) var dictationNote: String?

    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var ticker: Task<Void, Never>?
    /// What the overlay shows now, so it is redrawn only when it changes.
    @ObservationIgnored private var shownPhases: [AudioSync.Phase] = []

    static let rates: [Float] = [1, 1.5, 2]

    init() {
        recorder.onFinish = { [weak self] recording, url in self?.finished(recording, url: url) }
    }

    var recordings: [Recording] { document?.recordings ?? [] }
    var current: Recording? { recordings.first { $0.id == selected } }

    // MARK: Recording

    private func finished(_ recording: Recording, url: URL) {
        guard let document else { return }
        do {
            try document.addRecording(recording, audio: url)
        } catch {
            recorder.problem = error.localizedDescription
            return
        }
        guard !isClosing else { return }
        Task { await transcribe(recording) }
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
        tick()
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

    private func tick() {
        guard let player else { return }
        time = player.currentTime
        if isPlaying, !player.isPlaying {
            isPlaying = false
            ticker?.cancel()
            ticker = nil
        }
        syncInk()
    }

    // MARK: Ink

    private var overlay: AudioInkLayerView? {
        (canvas?.superview as? CanvasContainerView)?.audioLayer
    }

    /// Fades upcoming ink and tints recent ink for the playhead.
    func syncInk() {
        guard let overlay, let canvas else { return }
        guard let recording = current else {
            if !shownPhases.isEmpty || overlay.isShowing { overlay.show(upcoming: nil, recent: nil) }
            shownPhases = []
            return
        }
        let strokes = canvas.drawing.strokes
        let phases = AudioSync.phases(of: strokes.map(\.path.creationDate), in: recording, at: time)
        guard phases != shownPhases else { return }
        shownPhases = phases
        let upcoming = zip(strokes, phases).filter { $0.1 == .upcoming }.map(\.0)
        let recent = zip(strokes, phases).filter { $0.1 == .recent }.map(\.0)
        overlay.show(upcoming: upcoming.isEmpty ? nil : PKDrawing(strokes: upcoming),
                     recent: recent.isEmpty ? nil : PKDrawing(strokes: recent))
    }

    /// Counts of faded and tinted strokes on screen (for checks).
    var overlayCounts: (upcoming: Int, recent: Int) {
        (shownPhases.filter { $0 == .upcoming }.count, shownPhases.filter { $0 == .recent }.count)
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

/// Above the ink: paints the paper color over ink written after the playhead
/// and tints the ink of the last few seconds. Takes no touches.
final class AudioInkLayerView: UIView {
    private var upcoming: PKDrawing?
    private var recent: PKDrawing?
    private var contentOffset: CGPoint = .zero
    private var zoomScale: CGFloat = 1
    /// Paper color, set with the sheet.
    var paperColor: UIColor = .white
    var inkStyle: UIUserInterfaceStyle = .light

    var isShowing: Bool { upcoming != nil || recent != nil }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show(upcoming: PKDrawing?, recent: PKDrawing?) {
        self.upcoming = upcoming
        self.recent = recent
        setNeedsDisplay()
    }

    func follow(contentOffset: CGPoint, zoomScale: CGFloat) {
        self.contentOffset = contentOffset
        self.zoomScale = zoomScale
        if isShowing { setNeedsDisplay() }
    }

    override func draw(_ rect: CGRect) {
        guard isShowing, zoomScale > 0, let context = UIGraphicsGetCurrentContext() else { return }
        let visible = CGRect(x: contentOffset.x / zoomScale, y: contentOffset.y / zoomScale,
                             width: bounds.width / zoomScale, height: bounds.height / zoomScale)
        let scale = zoomScale * (window?.screen.scale ?? 2)
        let traits = UITraitCollection(userInterfaceStyle: inkStyle)
        func paint(_ drawing: PKDrawing?, color: UIColor, alpha: CGFloat) {
            guard let drawing, drawing.bounds.intersects(visible) else { return }
            var image: UIImage?
            traits.performAsCurrent { image = drawing.image(from: visible, scale: scale) }
            guard let image else { return }
            context.saveGState()
            context.setAlpha(alpha)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            image.draw(in: bounds)
            context.setBlendMode(.sourceIn)
            color.setFill()
            context.fill(bounds)
            context.endTransparencyLayer()
            context.restoreGState()
        }
        paint(upcoming, color: paperColor, alpha: 0.82)
        paint(recent, color: tintColor, alpha: 0.55)
    }
}
