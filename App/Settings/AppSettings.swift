import Foundation
import Observation

/// App-wide preferences, kept in user defaults.
@Observable @MainActor
final class AppSettings {
    static let shared = AppSettings()

    /// Fingers draw too, instead of only scrolling, when Apple Pencil is in use.
    var fingerDrawing: Bool {
        didSet { defaults.set(fingerDrawing, forKey: "fingerDrawing") }
    }
    /// Draw a shape and hold to clean it up.
    var shapeSnapping: Bool {
        didSet { defaults.set(shapeSnapping, forKey: "shapeSnapping") }
    }
    /// Two-finger tap undoes, three-finger tap redoes.
    var fingerTapUndo: Bool {
        didSet { defaults.set(fingerTapUndo, forKey: "fingerTapUndo") }
    }

    /// Recording goes on when the screen locks or the app leaves the
    /// foreground; off, it pauses then (decision 0031).
    var keepRecordingWhenLocked: Bool {
        didSet { defaults.set(keepRecordingWhenLocked, forKey: "keepRecordingWhenLocked") }
    }

    @ObservationIgnored private let defaults = UserDefaults.standard

    private init() {
        defaults.register(defaults: ["fingerDrawing": false, "shapeSnapping": true, "fingerTapUndo": true,
                                     "keepRecordingWhenLocked": true])
        fingerDrawing = defaults.bool(forKey: "fingerDrawing")
        shapeSnapping = defaults.bool(forKey: "shapeSnapping")
        fingerTapUndo = defaults.bool(forKey: "fingerTapUndo")
        keepRecordingWhenLocked = defaults.bool(forKey: "keepRecordingWhenLocked")
    }
}
