import OpenInkCore
import PencilKit
import UIKit
import Vision

/// Turns handwriting into searchable text with Vision. Runs off the main
/// thread; the ink is rendered dark-on-white whatever the paper looks like.
enum HandwritingRecognizer {
    /// Longest side of one rendered region, in pixels.
    private static let maxPixels: CGFloat = 3000

    nonisolated static func recognize(_ drawing: PKDrawing, pages: PaperPages?) -> String {
        guard !drawing.strokes.isEmpty else { return "" }
        if let pages {
            return recognizePages(drawing, pages: pages).filter { !$0.isEmpty }.joined(separator: "\n")
        }
        return tiles(covering: drawing)
            .map { recognize(drawing, in: $0) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    /// The handwriting on each page of a page note, "" for a page without ink.
    nonisolated static func recognizePages(_ drawing: PKDrawing, pages: PaperPages) -> [String] {
        (0..<pages.count).map { index in
            let page = CGRect(pages.layout.frame(ofPage: index))
            guard drawing.strokes.contains(where: { $0.renderBounds.intersects(page) }) else { return "" }
            return recognize(drawing, in: page)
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

    private static func recognize(_ drawing: PKDrawing, in region: CGRect) -> String {
        let scale = min(maxPixels / max(region.width, region.height), 2)
        var ink = UIImage()
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            ink = drawing.image(from: region, scale: scale)
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: region.width * scale, height: region.height * scale)
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            ink.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let cgImage = image.cgImage else { return "" }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["ko-KR", "en-US"]
        request.usesLanguageCorrection = true
        do {
            try VNImageRequestHandler(cgImage: cgImage).perform([request])
        } catch {
            return ""
        }
        // Top to bottom, then left to right (Vision's y axis points up).
        let lines = (request.results ?? [])
            .sorted { a, b in
                abs(a.boundingBox.midY - b.boundingBox.midY) > 0.01
                    ? a.boundingBox.midY > b.boundingBox.midY
                    : a.boundingBox.minX < b.boundingBox.minX
            }
            .compactMap { $0.topCandidates(1).first?.string }
        return lines.joined(separator: "\n")
    }
}
