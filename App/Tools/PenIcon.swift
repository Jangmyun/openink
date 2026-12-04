import OpenInkCore
import SwiftUI

/// Upright pen icons drawn as shapes (no SF Symbol exists for a fountain pen
/// or a fineliner). Tinted by the foreground style; wood and cone parts are
/// lighter, and slits/stripes are cut out so they read at small sizes.
struct PenIcon: View {
    let type: InkTool

    /// Icons are drawn in a 16 × 30 box, tip up.
    private static let box = CGSize(width: 16, height: 30)

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / Self.box.width, size.height / Self.box.height)
            context.translateBy(x: (size.width - Self.box.width * scale) / 2,
                                y: (size.height - Self.box.height * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            context.drawLayer { layer in
                draw(in: &layer)
            }
        }
        .accessibilityHidden(true)
    }

    private func draw(in context: inout GraphicsContext) {
        let solid = GraphicsContext.Shading.foreground
        func fill(_ path: Path, opacity: Double = 1) {
            var c = context
            c.opacity = opacity
            c.fill(path, with: solid)
        }
        func cut(_ path: Path, width: CGFloat) {
            var c = context
            c.blendMode = .destinationOut
            c.stroke(path, with: .color(.black), lineWidth: width)
        }
        func cutFill(_ path: Path) {
            var c = context
            c.blendMode = .destinationOut
            c.fill(path, with: .color(.black))
        }
        func line(_ a: CGPoint, _ b: CGPoint) -> Path {
            Path { $0.move(to: a); $0.addLine(to: b) }
        }
        let barrel = Path(roundedRect: CGRect(x: 3, y: 13, width: 10, height: 17), cornerRadius: 1.5)

        switch type {
        case .fountainPen:
            fill(barrel)
            fill(Path { p in
                p.move(to: CGPoint(x: 3.5, y: 13))
                p.addCurve(to: CGPoint(x: 8, y: 1), control1: CGPoint(x: 3.5, y: 8), control2: CGPoint(x: 6, y: 4))
                p.addCurve(to: CGPoint(x: 12.5, y: 13), control1: CGPoint(x: 10, y: 4), control2: CGPoint(x: 12.5, y: 8))
                p.closeSubpath()
            })
            cut(line(CGPoint(x: 8, y: 2.5), CGPoint(x: 8, y: 8.5)), width: 0.9)
            cutFill(Path(ellipseIn: CGRect(x: 6.9, y: 8.4, width: 2.2, height: 2.2)))
            cut(line(CGPoint(x: 3, y: 15.5), CGPoint(x: 13, y: 15.5)), width: 0.8)

        case .pencil:
            fill(Path(roundedRect: CGRect(x: 3, y: 13, width: 10, height: 17), cornerRadius: 0.5))
            cut(line(CGPoint(x: 6.3, y: 13), CGPoint(x: 6.3, y: 30)), width: 0.7)
            cut(line(CGPoint(x: 9.7, y: 13), CGPoint(x: 9.7, y: 30)), width: 0.7)
            // Sharpened wood, then the graphite tip.
            fill(Path { p in
                p.move(to: CGPoint(x: 3, y: 13))
                p.addLine(to: CGPoint(x: 8, y: 3))
                p.addLine(to: CGPoint(x: 13, y: 13))
                p.closeSubpath()
            }, opacity: 0.4)
            fill(Path { p in
                p.move(to: CGPoint(x: 6.5, y: 6))
                p.addLine(to: CGPoint(x: 8, y: 3))
                p.addLine(to: CGPoint(x: 9.5, y: 6))
                p.closeSubpath()
            })

        case .monoline:
            fill(barrel)
            fill(Path { p in
                p.move(to: CGPoint(x: 3, y: 13))
                p.addLine(to: CGPoint(x: 6.5, y: 8))
                p.addLine(to: CGPoint(x: 9.5, y: 8))
                p.addLine(to: CGPoint(x: 13, y: 13))
                p.closeSubpath()
            }, opacity: 0.55)
            // Fineliner needle tip.
            fill(Path(CGRect(x: 7.2, y: 2, width: 1.6, height: 6)))

        default: // ballpoint
            fill(barrel)
            cut(line(CGPoint(x: 3, y: 16), CGPoint(x: 13, y: 16)), width: 0.8)
            fill(Path { p in
                p.move(to: CGPoint(x: 3, y: 13))
                p.addLine(to: CGPoint(x: 7, y: 4.5))
                p.addLine(to: CGPoint(x: 9, y: 4.5))
                p.addLine(to: CGPoint(x: 13, y: 13))
                p.closeSubpath()
            }, opacity: 0.55)
            fill(Path(ellipseIn: CGRect(x: 6.8, y: 2.6, width: 2.4, height: 2.4)))
        }
    }
}
