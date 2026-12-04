#if DEBUG
import Foundation
import PencilKit
import QuartzCore
import UIKit

/// `-sampleLibrary -debugStress <count> -debugOpen "스트레스 <count>"`: a note
/// with many handwriting-like strokes, and measurements of opening and
/// panning it, logged as `[OpenInk] stress …`. For decision record 0017.
@MainActor
enum DebugStress {
    /// Lines of short strokes, like a long handwritten note 800 pt wide.
    nonisolated static func handwriting(strokes count: Int) -> PKDrawing {
        let colors: [UIColor] = [.black, .black, .black, .systemBlue]
        let perLine = 60
        return PKDrawing(strokes: (0..<count).map { index in
            let line = index / perLine, column = index % perLine
            let origin = CGPoint(x: 10_000 + CGFloat(column) * 13, y: 10_000 + CGFloat(line) * 40)
            let points = (0..<24).map { j in
                let t = CGFloat(j) / 23
                let x = origin.x + t * 10 + sin(t * 9 + CGFloat(index)) * 2
                let y = origin.y + sin(t * 6 + CGFloat(index % 7)) * 9
                return PKStrokePoint(location: CGPoint(x: x, y: y), timeOffset: Double(j) * 0.01,
                                     size: CGSize(width: 2.5, height: 2.5), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            return PKStroke(ink: PKInk(.pen, color: colors[index % colors.count]),
                            path: PKStrokePath(controlPoints: points, creationDate: .now))
        })
    }

    static func log(_ label: String, since start: ContinuousClock.Instant) {
        let ms = Double((ContinuousClock.now - start).components.attoseconds) / 1e15
            + Double((ContinuousClock.now - start).components.seconds) * 1000
        print("[OpenInk] stress \(label): \(String(format: "%.0f", ms)) ms, memory \(memoryMB()) MB")
    }

    /// The app's physical memory footprint.
    static func memoryMB() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint / 1_048_576) : -1
    }

    /// Scrolls through the note for a few seconds, then zooms out and back,
    /// counting frames that took longer than two display refreshes.
    static func measurePan(_ canvas: PKCanvasView) async {
        let recorder = FrameRecorder()
        let start = canvas.contentOffset
        recorder.start()
        // Pan down 40 pt per frame for 3 s.
        for step in 0..<180 {
            canvas.contentOffset = CGPoint(x: start.x, y: start.y + CGFloat(step) * 40)
            try? await Task.sleep(for: .milliseconds(16))
        }
        let pan = recorder.stop()
        print("[OpenInk] stress pan: \(pan), memory \(memoryMB()) MB")

        recorder.start()
        let zoom = canvas.zoomScale
        for step in 0..<90 {
            let t = CGFloat(step) / 89
            canvas.setZoomScale(zoom * (1 - 0.85 * sin(t * .pi)), animated: false)
            try? await Task.sleep(for: .milliseconds(16))
        }
        let zooming = recorder.stop()
        print("[OpenInk] stress zoom out/in: \(zooming), memory \(memoryMB()) MB")
    }
}

/// Collects display frame intervals with a display link.
@MainActor
private final class FrameRecorder: NSObject {
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var intervals: [CFTimeInterval] = []

    func start() {
        intervals = []
        last = 0
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() -> String {
        link?.invalidate()
        link = nil
        guard !intervals.isEmpty else { return "no frames" }
        let sorted = intervals.sorted()
        let expected = sorted[sorted.count / 2]
        let slow = intervals.filter { $0 > expected * 2 }.count
        let fps = Double(intervals.count) / intervals.reduce(0, +)
        return String(format: "%.0f fps avg, %d/%d frames over 2x, worst %.0f ms",
                      fps, slow, intervals.count, (sorted.last ?? 0) * 1000)
    }

    @objc private func tick(_ link: CADisplayLink) {
        if last > 0 { intervals.append(link.timestamp - last) }
        last = link.timestamp
    }
}
#endif
