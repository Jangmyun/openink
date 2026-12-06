import Foundation

/// A function graph block (decision 0022): functions of `x` plotted over a range.
public struct GraphContent: Codable, Hashable, Sendable {
    public struct Function: Codable, Hashable, Sendable {
        /// An expression in `x`, e.g. `sin(x)`, `x^2 - 3x + 1`.
        public var expression: String
        /// sRGB hex "#RRGGBBAA".
        public var color: String

        public init(expression: String, color: String) {
            self.expression = expression
            self.color = color
        }
    }

    public var functions: [Function]
    public var xMin: Double
    public var xMax: Double
    public var yMin: Double
    public var yMax: Double
    /// Size on the canvas, in points.
    public var width: Double
    public var height: Double
    public var showsGrid: Bool

    public static let colors = ["#1E5AD6FF", "#D7263DFF", "#2B8A3EFF", "#E8590CFF", "#7048E8FF"]

    public init(functions: [Function], xMin: Double = -10, xMax: Double = 10, yMin: Double = -6, yMax: Double = 6,
                width: Double = 480, height: Double = 320, showsGrid: Bool = true) {
        self.functions = functions
        self.xMin = xMin
        self.xMax = xMax
        self.yMin = yMin
        self.yMax = yMax
        self.width = width
        self.height = height
        self.showsGrid = showsGrid
    }

    /// A new graph: one function to start from.
    public static let starter = GraphContent(functions: [Function(expression: "sin(x)", color: colors[0])])

    /// The curve of `function` as separate polylines in graph units: a new
    /// piece starts where the function isn't defined or jumps off the range
    /// (so `tan(x)` and `1/x` aren't joined across their poles).
    public func curves(of function: Function, samples: Int = 400) -> [[Point]] {
        guard let expression = try? MathExpression(function.expression) else { return [] }
        var pieces: [[Point]] = []
        var current: [Point] = []
        let span = yMax - yMin
        var previous: Double?
        for i in 0...samples {
            let x = xMin + (xMax - xMin) * Double(i) / Double(samples)
            let y = expression.evaluate(x: x)
            // Off the chart by a lot, or a jump of more than the visible height: break the line.
            let usable = y.isFinite && y > yMin - 4 * span && y < yMax + 4 * span
            if !usable || (previous.map { abs(y - $0) > span } ?? false) {
                if current.count > 1 { pieces.append(current) }
                current = []
            }
            if usable { current.append(Point(x: x, y: y)) }
            previous = usable ? y : nil
        }
        if current.count > 1 { pieces.append(current) }
        return pieces
    }

    /// The text search finds: the functions.
    public var searchText: String { functions.map(\.expression).joined(separator: "\n") }
}

/// A small expression language for function graphs: numbers, `x`, `+ - * / ^`,
/// parentheses, implicit multiplication (`3x`, `2sin(x)`, `(x+1)(x-1)`),
/// `pi`/`π`, `e`, and `sin cos tan asin acos atan sqrt abs ln log exp`.
public struct MathExpression: Sendable {
    public enum ParseError: Error, Equatable {
        case unexpected(String)
        case unknownName(String)
        case empty
    }

    private indirect enum Node: Sendable {
        case number(Double)
        case x
        case negate(Node)
        case binary(Character, Node, Node)
        case function(String, Node)
    }

    private let root: Node

    public init(_ source: String) throws {
        var parser = Parser(tokens: try Self.tokenize(source))
        guard !parser.tokens.isEmpty else { throw ParseError.empty }
        root = try parser.expression()
        if let extra = parser.peek { throw ParseError.unexpected(extra.description) }
    }

    public func evaluate(x: Double) -> Double { Self.evaluate(root, x: x) }

    private static let functions: [String: @Sendable (Double) -> Double] = [
        "sin": { Foundation.sin($0) }, "cos": { Foundation.cos($0) }, "tan": { Foundation.tan($0) },
        "asin": { Foundation.asin($0) }, "acos": { Foundation.acos($0) }, "atan": { Foundation.atan($0) },
        "sqrt": { Foundation.sqrt($0) }, "abs": { Swift.abs($0) }, "ln": { Foundation.log($0) },
        "log": { Foundation.log10($0) }, "exp": { Foundation.exp($0) },
    ]

    private static func evaluate(_ node: Node, x: Double) -> Double {
        switch node {
        case .number(let value): return value
        case .x: return x
        case .negate(let inner): return -evaluate(inner, x: x)
        case .function(let name, let argument): return functions[name]?(evaluate(argument, x: x)) ?? .nan
        case .binary(let op, let a, let b):
            let l = evaluate(a, x: x), r = evaluate(b, x: x)
            switch op {
            case "+": return l + r
            case "-": return l - r
            case "*": return l * r
            case "/": return l / r
            default: return Foundation.pow(l, r)
            }
        }
    }

    // MARK: Tokens

    private enum Token: Equatable, CustomStringConvertible, Sendable {
        case number(Double)
        case name(String)
        case op(Character)
        case open, close

        var description: String {
            switch self {
            case .number(let v): String(v)
            case .name(let n): n
            case .op(let c): String(c)
            case .open: "("
            case .close: ")"
            }
        }
    }

    private static func tokenize(_ source: String) throws -> [Token] {
        var tokens: [Token] = []
        var chars = Array(source.lowercased().replacingOccurrences(of: "×", with: "*").replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "−", with: "-").replacingOccurrences(of: "π", with: "pi"))
        chars.append(" ")
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c.isWhitespace { i += 1; continue }
            if c.isNumber || c == "." {
                var j = i
                while j < chars.count, chars[j].isNumber || chars[j] == "." { j += 1 }
                guard let value = Double(String(chars[i..<j])) else { throw ParseError.unexpected(String(chars[i..<j])) }
                tokens.append(.number(value))
                i = j
            } else if c.isLetter {
                var j = i
                while j < chars.count, chars[j].isLetter { j += 1 }
                tokens.append(contentsOf: try names(String(chars[i..<j])))
                i = j
            } else if "+-*/^".contains(c) {
                tokens.append(.op(c)); i += 1
            } else if c == "(" || c == "[" {
                tokens.append(.open); i += 1
            } else if c == ")" || c == "]" {
                tokens.append(.close); i += 1
            } else {
                throw ParseError.unexpected(String(c))
            }
        }
        return tokens
    }

    /// Splits letters into names: `xsin` → `x`, `sin`; `pix` → `pi`, `x`.
    private static func names(_ word: String) throws -> [Token] {
        let known = Array(functions.keys) + ["pi", "e", "x"]
        var tokens: [Token] = []
        var rest = Substring(word)
        while !rest.isEmpty {
            guard let name = known.filter({ rest.hasPrefix($0) }).max(by: { $0.count < $1.count }) else {
                throw ParseError.unknownName(String(rest))
            }
            tokens.append(.name(name))
            rest = rest.dropFirst(name.count)
        }
        return tokens
    }

    // MARK: Parser (precedence climbing)

    private struct Parser {
        var tokens: [Token]
        var index = 0

        var peek: Token? { index < tokens.count ? tokens[index] : nil }

        mutating func next() -> Token? {
            defer { index += 1 }
            return peek
        }

        /// sum := term (('+' | '-') term)*
        mutating func expression() throws -> Node {
            var node = try term()
            while case .op(let op)? = peek, op == "+" || op == "-" {
                index += 1
                node = .binary(op, node, try term())
            }
            return node
        }

        /// term := unary (('*' | '/' | implicit) unary)*
        mutating func term() throws -> Node {
            var node = try unary()
            while true {
                if case .op(let op)? = peek, op == "*" || op == "/" {
                    index += 1
                    node = .binary(op, node, try unary())
                } else if startsFactor {
                    // Implicit multiplication: 3x, 2sin(x), (x+1)(x-1), x pi.
                    node = .binary("*", node, try power())
                } else {
                    return node
                }
            }
        }

        var startsFactor: Bool {
            switch peek {
            case .number?, .name?, .open?: true
            default: false
            }
        }

        /// unary := '-' unary | '+' unary | power
        mutating func unary() throws -> Node {
            if case .op(let op)? = peek, op == "-" || op == "+" {
                index += 1
                let inner = try unary()
                return op == "-" ? .negate(inner) : inner
            }
            return try power()
        }

        /// power := atom ('^' unary)?   (right-associative)
        mutating func power() throws -> Node {
            let base = try atom()
            if case .op("^")? = peek {
                index += 1
                return .binary("^", base, try unary())
            }
            return base
        }

        mutating func atom() throws -> Node {
            guard let token = next() else { throw ParseError.empty }
            switch token {
            case .number(let value): return .number(value)
            case .open:
                let inner = try expression()
                guard case .close? = next() else { throw ParseError.unexpected(")") }
                return inner
            case .name("x"): return .x
            case .name("pi"): return .number(.pi)
            case .name("e"): return .number(M_E)
            case .name(let name):
                // A function: its argument in parentheses, or the next power (sin x, sin 2x → sin(2)·x).
                if case .open? = peek {
                    index += 1
                    let argument = try expression()
                    guard case .close? = next() else { throw ParseError.unexpected(")") }
                    return .function(name, argument)
                }
                return .function(name, try power())
            default:
                throw ParseError.unexpected(token.description)
            }
        }
    }
}
