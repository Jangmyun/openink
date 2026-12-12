import MetalKit
import OpenInkCore
import UIKit

/// Something that draws the sheet behind the canvas and follows its scroll/zoom.
protocol PaperBackground: UIView {
    var paper: PaperStyle { get set }
    /// Pages to draw for a page note; `nil` draws one endless sheet.
    var pages: PaperPages? { get set }
    func follow(contentOffset: CGPoint, zoomScale: CGFloat)
}

extension PaperView: PaperBackground {}

/// GPU sheet renderer. The fragment shader computes the pattern per pixel,
/// so a frame costs the same at any zoom and nothing is redrawn on the CPU.
/// Frames are presented inside the scroll view's Core Animation transaction
/// so the pattern never lags the ink.
final class PaperMetalView: MTKView, MTKViewDelegate, PaperBackground {
    var paper: PaperStyle = .default {
        didSet { if paper != oldValue { render() } }
    }
    var pages: PaperPages? {
        didSet { if pages != oldValue { render() } }
    }

    private var contentOffset: CGPoint = .zero
    private var zoomScale: CGFloat = 1
    private let commandQueue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState

    /// Compiled once per process and shared by every editor.
    private static let gpu: (device: MTLDevice, queue: MTLCommandQueue, pipeline: MTLRenderPipelineState)? = {
        do {
            guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
                throw PaperShaderError.noDevice
            }
            let library = try device.makeLibrary(source: PaperShader.source, options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "paper_vertex")
            descriptor.fragmentFunction = library.makeFunction(name: "paper_fragment")
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            let pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
            print("[OpenInk] paper renderer: Metal")
            return (device, queue, pipeline)
        } catch {
            print("[OpenInk] paper renderer: CPU fallback (\(error))")
            return nil
        }
    }()

    /// Returns `nil` when Metal is unavailable; callers fall back to `PaperView`.
    static func make() -> PaperMetalView? {
        gpu.map { PaperMetalView(device: $0.device, queue: $0.queue, pipeline: $0.pipeline) }
    }

    private init(device: MTLDevice, queue: MTLCommandQueue, pipeline: MTLRenderPipelineState) {
        self.commandQueue = queue
        self.pipeline = pipeline
        super.init(frame: .zero, device: device)

        colorPixelFormat = .bgra8Unorm
        framebufferOnly = true
        isPaused = true
        enableSetNeedsDisplay = false
        autoResizeDrawable = true
        isUserInteractionEnabled = false
        isOpaque = true
        presentsWithTransaction = true
        delegate = self
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func follow(contentOffset: CGPoint, zoomScale: CGFloat) {
        guard contentOffset != self.contentOffset || zoomScale != self.zoomScale else { return }
        self.contentOffset = contentOffset
        self.zoomScale = zoomScale
        render()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        render()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        render()
    }

    private func render() {
        guard bounds.width > 0, bounds.height > 0, window != nil else { return }
        draw()
        // Several presents in one Core Animation transaction (e.g. zoom and
        // offset set back to back) can leave an earlier frame on screen, so
        // when that happens draw the final state once more next turn.
        rendersThisTurn += 1
        if rendersThisTurn == 1 {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let repeated = self.rendersThisTurn > 1
                self.rendersThisTurn = 0
                if repeated { self.retryRender() }
            }
        }
    }

    private var rendersThisTurn = 0

    private var retryScheduled = false

    private func retryRender() {
        guard !retryScheduled else { return }
        retryScheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.retryScheduled = false
            self?.render()
        }
    }

    // MARK: MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    private var cornellUniform: SIMD3<Float> {
        guard let pages else { return .zero }
        let layout = CornellLayout(pageSize: pages.layout.pageSize, spacing: paper.spacing)
        return SIMD3(Float(layout.titleBottom), Float(layout.cueRight), Float(layout.summaryTop))
    }

    func draw(in view: MTKView) {
        guard zoomScale > 0,
              let pass = currentRenderPassDescriptor,
              let drawable = currentDrawable,
              let commands = commandQueue.makeCommandBuffer(),
              let encoder = commands.makeRenderCommandEncoder(descriptor: pass)
        else {
            // No drawable right now (e.g. several jumps in one run loop turn).
            // Try again next turn, or the screen keeps a stale frame until the
            // next scroll, since repeated `follow` calls with the same values
            // don't render.
            retryRender()
            return
        }

        var step = CGFloat(paper.spacing.points)
        while step * zoomScale < PaperRenderer.minimumScreenSpacing { step *= 2 }

        let ink = PaperRenderer.patternColor(for: paper).rgba
        var uniforms = PaperUniforms(
            origin: SIMD2(Float(contentOffset.x / zoomScale), Float(contentOffset.y / zoomScale)),
            scale: Float(zoomScale),
            step: Float(step),
            pixelsPerPoint: Float(contentScaleFactor),
            pattern: paper.pattern.shaderIndex,
            background: paper.uiColor.rgba,
            // Dots read lighter than lines at the same alpha; match the CPU renderer.
            ink: paper.pattern == .dots ? SIMD4(ink.x, ink.y, ink.z, min(ink.w * 1.6, 1)) : ink,
            pageOrigin: SIMD2(Float(pages?.layout.margin ?? 0), Float(pages?.layout.margin ?? 0)),
            pageSize: SIMD2(Float(pages?.layout.pageSize.width ?? 0), Float(pages?.layout.pageSize.height ?? 0)),
            pageStride: Float(pages?.layout.stride ?? 1),
            pageCount: Int32(pages?.count ?? 0),
            desk: PaperRenderer.deskColor(for: paper).rgba,
            cornell: cornellUniform,
            margin: SIMD4(paper.hasMarginLine && pages != nil
                              ? Float(PaperStyle.marginX(pageWidth: pages!.layout.pageSize.width)) : 0, 0, 0, 0),
            marginColor: PaperRenderer.marginColor(for: paper).rgba
        )

        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<PaperUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()

        // presentsWithTransaction: commit, wait until scheduled, then present
        // so this frame lands in the same CA transaction as the scroll.
        commands.commit()
        commands.waitUntilScheduled()
        drawable.present()
    }
}

private enum PaperShaderError: Error {
    case noDevice
}

/// Layout must match `PaperUniforms` in PaperShader.swift.
private struct PaperUniforms {
    var origin: SIMD2<Float>
    var scale: Float
    var step: Float
    var pixelsPerPoint: Float
    var pattern: Int32
    var background: SIMD4<Float>
    var ink: SIMD4<Float>
    var pageOrigin: SIMD2<Float>
    var pageSize: SIMD2<Float>
    var pageStride: Float
    var pageCount: Int32
    var desk: SIMD4<Float>
    var cornell: SIMD3<Float>
    var margin: SIMD4<Float>
    var marginColor: SIMD4<Float>
}

private extension PaperPattern {
    var shaderIndex: Int32 {
        switch self {
        case .blank: 0
        case .dots: 1
        case .grid: 2
        case .lines: 3
        case .cornell: 4
        }
    }
}

private extension UIColor {
    var rgba: SIMD4<Float> {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return SIMD4(Float(r), Float(g), Float(b), Float(a))
    }
}
