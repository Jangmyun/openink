import Foundation
import Testing
@testable import OpenInkCore

@Suite struct GraphTests {
    private func value(_ source: String, _ x: Double) throws -> Double {
        try MathExpression(source).evaluate(x: x)
    }

    @Test func arithmeticAndPrecedence() throws {
        #expect(try value("1 + 2 * 3", 0) == 7)
        #expect(try value("(1 + 2) * 3", 0) == 9)
        #expect(try value("2^3^2", 0) == 512)          // right-associative
        #expect(try value("-x^2", 3) == -9)            // power binds tighter than minus
        #expect(try value("x^2 - 3x + 1", 2) == -1)
        #expect(try value("10 / 4", 0) == 2.5)
    }

    @Test func implicitMultiplicationAndNames() throws {
        #expect(try value("3x", 2) == 6)
        #expect(try value("2sin(x)", .pi / 2) == 2)
        #expect(try value("(x+1)(x-1)", 3) == 8)
        #expect(abs(try value("2pi", 0) - 2 * .pi) < 1e-12)
        #expect(abs(try value("π", 0) - .pi) < 1e-12)
        #expect(abs(try value("e^x", 1) - M_E) < 1e-12)
        #expect(try value("xsin(0)", 5) == 0)
        #expect(try value("sqrt(16) + abs(-2) + log(100) + ln(1)", 0) == 8)
        #expect(try value("sin x", .pi / 2) == 1)
        #expect(try value("2 × 3 ÷ 4 − 1", 0) == 0.5)
    }

    @Test func errors() {
        #expect(throws: MathExpression.ParseError.empty) { try MathExpression("  ") }
        #expect(throws: MathExpression.ParseError.unknownName("y")) { try MathExpression("y + 1") }
        #expect(throws: (any Error).self) { try MathExpression("(x + 1") }
        #expect(throws: (any Error).self) { try MathExpression("x +") }
        #expect(throws: (any Error).self) { try MathExpression("x $ 2") }
    }

    @Test func curvesBreakAtPoles() {
        let graph = GraphContent(functions: [], xMin: -2, xMax: 2, yMin: -5, yMax: 5)
        let hyperbola = graph.curves(of: .init(expression: "1/x", color: "#000000FF"), samples: 400)
        #expect(hyperbola.count == 2)
        #expect(hyperbola.allSatisfy { $0.count > 10 })
        let line = graph.curves(of: .init(expression: "x", color: "#000000FF"))
        #expect(line.count == 1 && line[0].first?.x == -2 && line[0].last?.x == 2)
        let root = graph.curves(of: .init(expression: "sqrt(x)", color: "#000000FF"))
        #expect(root.count == 1 && (root[0].first?.x ?? -1) >= 0)
        #expect(graph.curves(of: .init(expression: "oops(", color: "#000000FF")).isEmpty)
    }

    @Test func graphBlocksRoundTripAndBumpTheFormat() throws {
        var note = Note(title: "graph", kind: .infinite)
        let graph = GraphContent.starter
        try note.insert(Block(placement: .canvas(origin: Point(x: 1, y: 2)), content: .graph(graph)))
        #expect(note.formatVersion == 5)
        let decoded = try JSONDecoder().decode(Note.self, from: JSONEncoder().encode(note))
        #expect(decoded == note)
    }

    @Test func chartEntriesReadNumbers() throws {
        var chart = ChartContent.starter
        chart.data.rows[2][1] = "1,200"
        chart.data.rows[3][2] = "n/a"
        let entries = chart.entries
        #expect(chart.series == ["A", "B"])
        #expect(entries.count == 5)
        #expect(entries.contains(ChartContent.Entry(label: "2월", series: "A", value: 1200)))
        #expect(!entries.contains { $0.label == "3월" && $0.series == "B" })
        var note = Note(title: "chart", kind: .infinite)
        try note.insert(Block(placement: .canvas(origin: .zero), content: .chart(chart)))
        #expect(note.formatVersion == 5)
        #expect(try JSONDecoder().decode(Note.self, from: JSONEncoder().encode(note)) == note)
    }
}
