import OpenInkCore
import PencilKit
import SwiftUI
import Synchronization
import UIKit
import Vision

/// Reads lassoed handwriting as text on the device with Vision, keeping the
/// written lines. The ink is rendered dark-on-white whatever the paper looks like.
enum InkTextRecognizer {
    struct Result: Sendable {
        var text: String
        var fragments: [TextFragment]
        /// Mean recognizer confidence of the fragments, 0…1 (0 when none).
        var confidence: Double
    }

    /// Languages Vision reads at the accurate level on this device.
    nonisolated static let supportedLanguages: [String] = {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        return (try? request.supportedRecognitionLanguages()) ?? ["en-US"]
    }()

    /// The languages to read in for a Settings choice ("" = automatic, from
    /// the device's preferred languages).
    nonisolated static func resolution(choice: String) -> RecognitionLanguages.Resolution {
        RecognitionLanguages.resolve(preferred: Locale.preferredLanguages, supported: supportedLanguages, choice: choice)
    }

    /// A language identifier's name in the app's language ("Korean", "일본어",
    /// "Chinese, Simplified", …): the region only shows when Vision has no other.
    nonisolated static func name(of identifier: String) -> String {
        let parts = identifier.split(whereSeparator: { $0 == "-" || $0 == "_" })
        if parts.contains(where: { $0.count == 4 }) {
            return Locale.current.localizedString(forIdentifier: identifier) ?? identifier
        }
        return parts.first.flatMap { Locale.current.localizedString(forLanguageCode: String($0)) } ?? identifier
    }

    /// Longest side of one rendered band, in pixels, and the tallest band in points.
    private static let maxPixels: CGFloat = 3000
    private static let maxBandHeight: Double = 1200

    /// Recognizes the strokes band by band (cut only between rows of ink),
    /// reporting progress 0…1 after each band. Call off the main thread.
    nonisolated static func recognize(_ drawing: PKDrawing, languages: [String],
                                      progress: @Sendable (Double) -> Void = { _ in }) -> Result {
        let strokes = drawing.strokes
        guard !strokes.isEmpty else { return Result(text: "", fragments: [], confidence: 0) }
        let bounds = drawing.bounds
        let spans = strokes.map { (minY: Double($0.renderBounds.minY), maxY: Double($0.renderBounds.maxY)) }
        let bands = TextLayout.bands(spans, maxHeight: maxBandHeight)
        var fragments: [TextFragment] = []
        for (index, band) in bands.enumerated() {
            if Task.isCancelled { break }
            let inBand = strokes.filter { Double($0.renderBounds.midY) >= band.minY && Double($0.renderBounds.midY) <= band.maxY }
            let region = CGRect(x: bounds.minX, y: band.minY, width: bounds.width, height: band.maxY - band.minY)
                .insetBy(dx: -24, dy: -24)
            fragments += bestReading(PKDrawing(strokes: inBand), in: region, languages: languages)
            progress(Double(index + 1) / Double(bands.count))
        }
        let confidence = fragments.isEmpty ? 0 : fragments.map(\.confidence).reduce(0, +) / Double(fragments.count)
        return Result(text: TextLayout.text(fragments), fragments: fragments, confidence: confidence)
    }

    /// Reads with the languages in order; if that reads little, tries again
    /// with each other language first (two more passes at most) and keeps
    /// the most confident reading.
    private nonisolated static func bestReading(_ drawing: PKDrawing, in region: CGRect, languages: [String]) -> [TextFragment] {
        func confidence(_ fragments: [TextFragment]) -> Double {
            fragments.isEmpty ? 0 : fragments.map(\.confidence).reduce(0, +) / Double(fragments.count)
        }
        guard !Task.isCancelled, let image = render(drawing, in: region) else { return [] }
        var best: [TextFragment] = []
        for attempt in RecognitionLanguages.attempts(languages).prefix(3) {
            if Task.isCancelled { break }
            let fragments = recognize(image, of: region, languages: attempt)
            if confidence(fragments) > confidence(best) { best = fragments }
            if confidence(best) >= 0.6 { break }
        }
        return best
    }

    #if DEBUG
    /// Vision passes run by Convert to Text (debug checks of cancellation).
    nonisolated static let debugPasses = Atomic<Int>(0)
    #endif

    /// The ink dark on white, at up to 2 pixels per point.
    private nonisolated static func render(_ drawing: PKDrawing, in region: CGRect) -> CGImage? {
        let scale = min(maxPixels / max(region.width, region.height), 2)
        var ink = UIImage()
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            ink = drawing.image(from: region, scale: scale)
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: (region.width * scale).rounded(), height: (region.height * scale).rounded())
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            ink.draw(in: CGRect(origin: .zero, size: size))
        }
        return image.cgImage
    }

    /// The text Vision finds in a rendered region, in canvas points.
    private nonisolated static func recognize(_ cgImage: CGImage, of region: CGRect, languages: [String]) -> [TextFragment] {
        #if DEBUG
        debugPasses.add(1, ordering: .relaxed)
        #endif
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = languages
        request.usesLanguageCorrection = true
        do {
            try VNImageRequestHandler(cgImage: cgImage).perform([request])
        } catch {
            return []
        }
        // Vision's boxes are normalized with y up; fragments use canvas points, y down.
        return (request.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let box = observation.boundingBox
            return TextFragment(text: candidate.string,
                                minX: Double(region.minX + box.minX * region.width),
                                minY: Double(region.minY + (1 - box.maxY) * region.height),
                                maxX: Double(region.minX + box.maxX * region.width),
                                maxY: Double(region.minY + (1 - box.minY) * region.height),
                                confidence: Double(candidate.confidence))
        }
    }
}

/// The text read from lassoed ink, while it's read and after.
@Observable @MainActor
final class InkTextModel {
    var progress: Double = 0
    var isRecognizing = true
    var text = ""
    var confidence: Double = 0
    var copied = false
    let languages: [String]
    let unsupported: [String]
    /// The recognition, off the main thread; cancelled when the popover goes.
    @ObservationIgnored private var work: Task<InkTextRecognizer.Result, Never>?

    init(drawing: PKDrawing, choice: String) {
        let resolution = InkTextRecognizer.resolution(choice: choice)
        languages = resolution.languages
        unsupported = resolution.unsupported
        let languages = resolution.languages
        let work = Task.detached(priority: .userInitiated) { [weak self] in
            InkTextRecognizer.recognize(drawing, languages: languages) { value in
                Task { @MainActor in self?.progress = max(self?.progress ?? 0, value) }
            }
        }
        self.work = work
        Task { [weak self] in
            let result = await work.value
            guard let self, !work.isCancelled else { return }
            self.text = result.text
            self.confidence = result.confidence
            self.isRecognizing = false
        }
    }

    /// Stops recognizing (between bands and passes).
    func cancel() { work?.cancel() }

    func copy() {
        UIPasteboard.general.string = text
        copied = true
    }
}

/// Shows the text read from lassoed ink for fixing, then copying or sharing.
struct InkTextSheet: View {
    @Bindable var model: InkTextModel
    var onDone: () -> Void

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                if model.isRecognizing {
                    VStack(spacing: 12) {
                        ProgressView(value: model.progress)
                        Text("손글씨를 읽는 중…")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding()
                } else if model.text.isEmpty && model.confidence == 0 {
                    ContentUnavailableView("인식된 글자가 없습니다", systemImage: "text.viewfinder",
                                           description: Text(unsupportedNote ?? String(localized: "글씨가 또렷한지, 설정의 인식 언어가 맞는지 확인하세요.")))
                } else {
                    TextEditor(text: $model.text)
                        .font(.body)
                        .scrollContentBackground(.hidden)
                        .padding(8)
                        .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 10))
                    if model.confidence < 0.4 {
                        Label("인식 결과가 정확하지 않을 수 있습니다. 복사하기 전에 확인하세요.", systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                }
                Text(footer)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding()
            // Closed any way (also by tapping outside the popover): stop reading.
            .onDisappear { model.cancel() }
            .navigationTitle("텍스트로 변환")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { onDone() }
                }
                ToolbarItemGroup(placement: .confirmationAction) {
                    ShareLink(item: model.text) {
                        Label("공유", systemImage: "square.and.arrow.up")
                    }
                    .disabled(model.isRecognizing || model.text.isEmpty)
                    Button {
                        model.copy()
                        Task {
                            try? await Task.sleep(for: .milliseconds(600))
                            onDone()
                        }
                    } label: {
                        Label(model.copied ? String(localized: "복사했습니다") : String(localized: "복사"),
                              systemImage: model.copied ? "checkmark" : "doc.on.doc")
                            .labelStyle(.titleAndIcon)
                    }
                    .disabled(model.isRecognizing || model.text.isEmpty)
                }
            }
        }
    }

    private var unsupportedNote: String? {
        guard !model.unsupported.isEmpty else { return nil }
        let names = model.unsupported.map(InkTextRecognizer.name(of:)).formatted(.list(type: .and))
        return String(localized: "\(names) 글씨는 인식할 수 없습니다.")
    }

    private var footer: String {
        let names = model.languages.map(InkTextRecognizer.name(of:)).formatted(.list(type: .and))
        let languages = String(localized: "인식 언어: \(names)")
        guard let unsupportedNote, !model.isRecognizing, !(model.text.isEmpty && model.confidence == 0) else { return languages }
        return languages + "\n" + unsupportedNote
    }
}

/// The recognition language choice in Settings.
struct RecognitionLanguagePicker: View {
    @Binding var choice: String

    var body: some View {
        Picker(selection: $choice) {
            Text("자동(기기 언어)").tag("")
            ForEach(languages, id: \.self) { language in
                Text(InkTextRecognizer.name(of: language)).tag(language)
            }
        } label: {
            Label("텍스트로 변환할 언어", systemImage: "character.textbox")
        }
    }

    private var languages: [String] {
        InkTextRecognizer.supportedLanguages.sorted {
            InkTextRecognizer.name(of: $0).localizedStandardCompare(InkTextRecognizer.name(of: $1)) == .orderedAscending
        }
    }
}
