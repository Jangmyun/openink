import CoreGraphics
import Foundation

/// Launch arguments for checking UI on a device without touching it, e.g.
/// `devicectl device process launch … -- -openFirstNote -debugUI colorPicker`.
/// Debug builds only.
enum DebugLaunch {
    #if DEBUG
    private static let arguments = ProcessInfo.processInfo.arguments

    private static func value(for key: String) -> String? {
        guard let index = arguments.firstIndex(of: "-\(key)"), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    /// Open the most recent note on launch.
    static let openFirstNote = arguments.contains("-openFirstNote")
    /// Open the note with this title on launch.
    static let openTitle = value(for: "debugOpen")
    /// Extra vertical scroll when a page note opens, in screen points.
    static let scrollY = value(for: "debugScrollY").flatMap(Double.init).map { CGFloat($0) } ?? 0
    /// A piece of UI to show once the editor appears:
    /// `colorPicker`, `colorAdd`, `penTypes`, `placement`, `paper`.
    static let ui = value(for: "debugUI")
    /// Use a throwaway library with sample notes and folders.
    static let sampleLibrary = arguments.contains("-sampleLibrary") || showcaseLibrary
    /// Use a throwaway library of polished sample notes, for App Store screenshots.
    static let showcaseLibrary = arguments.contains("-showcaseLibrary")
    /// Sidebar selection on launch: `all`, `favorites`, or a folder name.
    static let select = value(for: "debugSelect")
    /// Library search text on launch.
    static let search = value(for: "debugSearch")
    /// Tool bar layout for this launch only (not saved): a placement name,
    /// or `floatingVertical`.
    static let toolbar = value(for: "debugToolbar")
    /// Adds a sample note with this many handwriting-like strokes and
    /// measures opening and panning it (with `-sampleLibrary`).
    static let stress = value(for: "debugStress").flatMap(Int.init)
    /// `-debugFuzzAudio <seed> <steps>` (with `-sampleLibrary`): random recording, playback and note operations.
    static let fuzzAudio: (seed: UInt64, steps: Int)? = {
        guard let index = arguments.firstIndex(of: "-debugFuzzAudio"), index + 2 < arguments.count,
              let seed = UInt64(arguments[index + 1]), let steps = Int(arguments[index + 2]) else { return nil }
        return (seed, steps)
    }()
    /// `-debugFuzzDocument <seed> <steps>` (with `-sampleLibrary`): random edits of a text
    /// document through its real text view, checked after every step. `-debugFuzzSeeds <n>`
    /// runs n seeds from `seed` on; `-debugFuzzVerbose` logs every step.
    static let fuzzDocument: (seed: UInt64, steps: Int)? = {
        guard let index = arguments.firstIndex(of: "-debugFuzzDocument"), index + 2 < arguments.count,
              let seed = UInt64(arguments[index + 1]), let steps = Int(arguments[index + 2]) else { return nil }
        return (seed, steps)
    }()
    static let fuzzSeeds = value(for: "debugFuzzSeeds").flatMap(Int.init) ?? 1
    static let fuzzVerbose = arguments.contains("-debugFuzzVerbose")
    /// Lays the app out in a smaller window, "WIDTHxHEIGHT" in points (e.g.
    /// `834x1194`, an 11-inch iPad upright), to check layouts of other iPads.
    static let windowSize: CGSize? = value(for: "debugWindowSize").flatMap { text in
        let parts = text.split(separator: "x").compactMap { Double($0) }
        return parts.count == 2 ? CGSize(width: parts[0], height: parts[1]) : nil
    }
    #else
    static let windowSize: CGSize? = nil
    static let sampleLibrary = false
    static let showcaseLibrary = false
    static let select: String? = nil
    static let search: String? = nil
    static let toolbar: String? = nil
    static let openFirstNote = false
    static let openTitle: String? = nil
    static let scrollY: CGFloat = 0
    static let ui: String? = nil
    static let stress: Int? = nil
    static let fuzzDocument: (seed: UInt64, steps: Int)? = nil
    #endif
}
