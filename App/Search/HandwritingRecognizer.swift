import OpenInkCore
import PencilKit
import UIKit
import Vision

/// Ink drawn dark on white for Vision, as paths into a bitmap of our own
/// (see `VectorInk.drawForReading`), not through PencilKit's image.
enum InkReading {
    nonisolated static func image(of drawing: PKDrawing, in region: CGRect, scale: CGFloat) -> CGImage? {
        let width = max(Int((region.width * scale).rounded()), 1), height = max(Int((region.height * scale).rounded()), 1)
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // CGContext is y-up; the ink is drawn y-down like the canvas.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        VectorInk.drawForReading(drawing, in: region, scale: scale, context: context, minWidth: 1.5)
        return context.makeImage()
    }
}

/// Turns handwriting into searchable text with Vision. Runs off the main
/// thread; the ink is rendered dark-on-white whatever the paper looks like.
enum HandwritingRecognizer {
    /// Longest side of one rendered region, in pixels.
    private static let maxPixels: CGFloat = 3000

    /// One note's handwriting at a time. Closing notes quickly started a
    /// recognition each, all at once on as many threads, every one holding
    /// its rendered pages while Vision read them: in `-debugFuzz` the app's
    /// footprint climbed to over 2 GB (about 300 MB with this queue).
    private static let queue = DispatchQueue(label: "OpenInk.handwriting", qos: .utility)

    /// Runs blocking recognition on a GCD queue instead of Swift's
    /// cooperative thread pool. Several Vision reads started together on the
    /// pool soon after launch (an open note's recognition, notes just closed,
    /// the library indexer) could hang for good, and with the pool's few
    /// threads stuck, a note's save then never ran (`-debugFuzz`, `-debugRenderRace`).
    nonisolated static func offPool<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            queue.async {
                // A GCD worker drains its autorelease pool only now and then:
                // without this, the rendered images (IOSurfaces of 15-30 MB
                // each) piled up across recognitions.
                continuation.resume(returning: autoreleasepool { work() })
            }
        }
    }

    /// The languages search reads handwriting in: the same as Convert to
    /// Text (Settings › Handwriting Recognition, or the device's languages).
    nonisolated static func languages() -> [String] {
        InkTextRecognizer.resolution(choice: UserDefaults.standard.string(forKey: "textRecognitionLanguage") ?? "").languages
    }

    /// `languages`: nil reads in `languages()`. `retries` (the background
    /// indexer, with more than one non-English language): also read with
    /// each other language first (see `attempts`) and keep every reading's
    /// lines. Open notes read once, in the resolved order. Stops early when
    /// the task is cancelled.
    nonisolated static func recognize(_ drawing: PKDrawing, pages: PaperPages?, languages: [String]? = nil,
                                      retries: Bool = false) -> String {
        guard !drawing.strokes.isEmpty else { return "" }
        let languages = languages ?? Self.languages()
        if let pages {
            return recognizePages(drawing, pages: pages, languages: languages, retries: retries)
                .filter { !$0.isEmpty }.joined(separator: "\n")
        }
        return tiles(covering: drawing)
            .map { Task.isCancelled ? "" : recognize(drawing, in: $0, languages: languages, retries: retries) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    /// The handwriting on each page of a page note, "" for a page without ink.
    nonisolated static func recognizePages(_ drawing: PKDrawing, pages: PaperPages, languages: [String]? = nil,
                                           retries: Bool = false) -> [String] {
        let languages = languages ?? Self.languages()
        return (0..<pages.count).map { index in
            let page = CGRect(pages.layout.frame(ofPage: index))
            guard !Task.isCancelled, drawing.strokes.contains(where: { $0.renderBounds.intersects(page) }) else { return "" }
            return recognize(drawing, in: page, languages: languages, retries: retries)
        }
    }

    /// The ink's bounds, split into roughly square tiles small enough to
    /// render at a readable scale, skipping tiles with no ink.
    private static func tiles(covering drawing: PKDrawing) -> [CGRect] {
        let bounds = drawing.bounds.insetBy(dx: -20, dy: -20)
        let tileSide: CGFloat = 2000
        let columns = max(Int((bounds.width / tileSide).rounded(.up)), 1)
        let rows = max(Int((bounds.height / tileSide).rounded(.up)), 1)
        let width = bounds.width / CGFloat(columns), height = bounds.height / CGFloat(rows)
        var result: [CGRect] = []
        for row in 0..<rows {
            for column in 0..<columns {
                let tile = CGRect(x: bounds.minX + CGFloat(column) * width, y: bounds.minY + CGFloat(row) * height,
                                  width: width, height: height)
                if drawing.strokes.contains(where: { $0.renderBounds.intersects(tile) }) {
                    result.append(tile)
                }
            }
        }
        return result
    }

    /// Reads a region with the languages in order. Vision reads mixed scripts
    /// well only in its first language (and only the first of several Chinese,
    /// Japanese or Korean languages), so with `retries` the region is also read
    /// with each other language first (up to `maxReadings` passes) and every
    /// reading's lines are kept for search.
    private static func recognize(_ drawing: PKDrawing, in region: CGRect, languages: [String], retries: Bool) -> String {
        // Each region's images go as soon as it's read, not with the whole note.
        autoreleasepool { recognizeRegion(drawing, in: region, languages: languages, retries: retries) }
    }

    private static func recognizeRegion(_ drawing: PKDrawing, in region: CGRect, languages: [String], retries: Bool) -> String {
        let scale = min(maxPixels / max(region.width, region.height), 2)
        guard let cgImage = InkReading.image(of: drawing, in: region, scale: scale), !Task.isCancelled else { return "" }

        let several = retries && RecognitionLanguages.needsSeveralReadings(languages)
        let orders = several ? Array(RecognitionLanguages.attempts(languages).prefix(maxReadings)) : [languages]
        let readings = orders.map { order -> [String] in
            if Task.isCancelled { return [] }
            // Top to bottom, then left to right (Vision's y axis points up).
            return read(cgImage, languages: order)
                .sorted { a, b in
                    abs(a.boundingBox.midY - b.boundingBox.midY) > 0.01
                        ? a.boundingBox.midY > b.boundingBox.midY
                        : a.boundingBox.minX < b.boundingBox.minX
                }
                .compactMap { $0.topCandidates(1).first?.string }
        }
        return RecognitionLanguages.mergeReadings(readings).joined(separator: "\n")
    }

    /// Readings per region at most (each costs one Vision pass): the
    /// resolved order and two more.
    private static let maxReadings = 3

    private static func read(_ cgImage: CGImage, languages: [String]) -> [VNRecognizedTextObservation] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = languages
        request.usesLanguageCorrection = true
        do {
            try VNImageRequestHandler(cgImage: cgImage).perform([request])
        } catch {
            return []
        }
        return request.results ?? []
    }
}
