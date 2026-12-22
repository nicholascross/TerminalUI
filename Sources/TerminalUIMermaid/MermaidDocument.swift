import Foundation
import TerminalUICore

/// A parsed diagram. Line numbers refer to the original Mermaid source, starting at one.
public struct MermaidDocument: Sendable {
    public struct ParseError: Error, CustomStringConvertible {
        public let line: Int
        public let message: String
        public var description: String {
            "Mermaid line \(line) — \(message)"
        }
    }

    enum Diagram {
        case flow(Flowchart)
        case sequence(SequenceDiagram)
    }

    public let source: String
    let diagram: Diagram

    /// Parses the contents of a Mermaid block, without Markdown fences.
    public init(_ source: String) throws(ParseError) {
        guard source.utf8.count <= 65536 else {
            throw ParseError(line: 1, message: "Diagram exceeds 64 KiB")
        }
        self.source = source
        var flow = Flowchart()
        var sequence = SequenceDiagram()
        var header: Int?
        var isSequence = false
        for (index, line) in source.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).enumerated() {
            let number = index + 1
            var remainder = line
            while !remainder.isEmpty {
                var statement = try Statement(next: &remainder, line: number, quotedLabels: !isSequence)
                if statement.rest.isEmpty { continue }
                if header == nil {
                    header = number
                    if statement.take("sequenceDiagram") {
                        isSequence = true
                    } else if statement.keyword("flowchart") || statement.keyword("graph") {
                        if statement.take("LR") {
                            flow.horizontal = true
                        } else if !statement.take("TD"), !statement.take("TB") {
                            throw statement.error("Expected TD, TB or LR")
                        }
                    } else {
                        throw statement.error("Expected flowchart, graph or sequenceDiagram")
                    }
                    guard statement.rest.isEmpty else { throw statement.error("Unexpected text after diagram header") }
                } else if isSequence {
                    try sequence.parse(&statement)
                } else {
                    try flow.parse(&statement)
                }
            }
        }
        guard isSequence ? !sequence.names.isEmpty : !flow.nodes.isEmpty else {
            throw ParseError(line: header ?? 1, message: "Empty diagram")
        }
        diagram = isSequence ? .sequence(sequence) : .flow(flow)
    }
}

private typealias ParseError = MermaidDocument.ParseError

private struct Statement {
    var rest: Substring
    let line: Int

    /// Consume one statement. A quoted flowchart label can contain both separators.
    init(next lineText: inout Substring, line: Int, quotedLabels: Bool) throws(ParseError) {
        self.line = line
        var quoted = false
        var end = lineText.endIndex
        var next = end
        for index in lineText.indices {
            let char = lineText[index]
            if char == "\"", quotedLabels { quoted.toggle() }
            if quoted { continue }
            if char == ";" {
                end = index
                next = lineText.index(after: index)
                break
            }
            if char == "%", lineText[index...].hasPrefix("%%") {
                end = index
                break
            }
        }
        if quoted { throw ParseError(line: line, message: "Unterminated quoted label") }
        let text = lineText[..<end]
        guard text.allSatisfy({ $0 == "\t" || CellWidth.isSafe($0) }) else {
            throw ParseError(line: line, message: "Unexpected control character")
        }
        rest = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\t", with: " ")[...]
        lineText = lineText[next...]
    }

    func error(_ message: String) -> ParseError {
        ParseError(line: line, message: message)
    }

    mutating func take(_ token: String) -> Bool {
        guard rest.hasPrefix(token) else { return false }
        rest = rest.dropFirst(token.count).drop(while: \.isWhitespace)
        return true
    }

    mutating func keyword(_ word: String) -> Bool {
        rest.hasPrefix(word) && rest.dropFirst(word.count).first?.isWhitespace == true && take(word)
    }

    mutating func identifier() throws(ParseError) -> String {
        let start = rest.startIndex
        while let char = rest.first {
            if char == "-" {
                if rest.hasPrefix("--") || rest.hasPrefix("->") || rest.hasPrefix("-.") { break }
            } else if !char.isLetter, !char.isNumber, char != "_" {
                break
            }
            rest.removeFirst()
        }
        let id = String(rest.base[start ..< rest.startIndex])
        guard !id.isEmpty, !id.hasSuffix("-") else { throw error("Expected an identifier") }
        rest = rest.drop(while: \.isWhitespace)
        return id
    }

    mutating func label(until end: String) throws(ParseError) -> String {
        let quoted = rest.first == "\""
        if quoted { rest.removeFirst() }
        guard let range = rest.range(of: quoted ? "\"" : end) else { throw error("Unterminated label") }
        let text = String(rest[..<range.lowerBound])
        rest = rest[range.upperBound...].drop(while: \.isWhitespace)
        if quoted, !take(end) { throw error("Expected \(end) after quoted label") }
        return try label(text)
    }

    func label(_ value: String) throws(ParseError) -> String {
        let text = value.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { throw error("Empty label") }
        guard text.utf8.count <= 2048 else { throw error("Label exceeds 2 KiB") }
        let label = text.replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "\\n", with: "\n")
        guard label.contains(where: { !$0.isWhitespace }) else { throw error("Empty label") }
        return label
    }
}

struct Flowchart {
    struct Node {
        var label: String
        var shape: BoxShape
    }

    struct Edge {
        let source: Int
        let target: Int
        let directed: Bool
        let dotted: Bool
        let label: String
    }

    var horizontal = false
    private(set) var nodes: [Node] = []
    private(set) var edges: [Edge] = []
    private var ids: [String: Int] = [:]

    fileprivate mutating func parse(_ input: inout Statement) throws(ParseError) {
        var source = try node(&input)
        while !input.rest.isEmpty {
            let directed: Bool
            let dotted = input.rest.hasPrefix("-.")
            var label = ""
            if input.take("-->") || input.take("-.->") {
                directed = true
            } else if input.take("---") || input.take("-.-") {
                directed = false
            } else if input.take("--") || input.take("-.") {
                label = try input.label(until: dotted ? ".->" : "-->")
                directed = true
            } else { throw input.error("Expected -->, ---, -.-> or -.- between nodes") }
            if label.isEmpty, input.take("|") { label = try input.label(until: "|") }
            let target = try node(&input)
            guard source != target else { throw input.error("Flowchart self-links are unsupported") }
            guard edges.count < 256 else { throw input.error("Too many links (maximum 256)") }
            edges.append(Edge(source: source, target: target, directed: directed, dotted: dotted, label: label))
            source = target
        }
    }

    private mutating func node(_ input: inout Statement) throws(ParseError) -> Int {
        let id = try input.identifier()
        guard !["subgraph", "end", "style", "classDef", "direction", "click"].contains(id) else {
            throw input.error("Unsupported flowchart statement")
        }
        let index = ids[id] ?? nodes.count
        if index == nodes.count {
            guard index < 128 else { throw input.error("Too many nodes (maximum 128)") }
            ids[id] = index
            try nodes.append(Node(label: input.label(id), shape: .rectangle))
        }
        let shape: BoxShape
        let close: String
        if input.take("[") {
            (shape, close) = (.rectangle, "]")
        } else if input.take("(") {
            (shape, close) = (.rounded, ")")
        } else if input.take("{") {
            (shape, close) = (.decision, "}")
        } else {
            return index
        }
        nodes[index] = try Node(label: input.label(until: close), shape: shape)
        return index
    }
}

struct SequenceDiagram {
    struct Message {
        let source: Int
        let target: Int
        let dashed: Bool
        let arrow: Bool
        let label: String
    }

    private(set) var names: [String] = []
    private(set) var messages: [Message] = []
    private var ids: [String: Int] = [:]
    private var numbered = false

    fileprivate mutating func parse(_ input: inout Statement) throws(ParseError) {
        if input.rest == "autonumber" {
            numbered = true
            return
        }
        let declaration = input.keyword("participant") || input.keyword("actor")
        let source = try participant(&input)
        if declaration {
            if input.keyword("as") {
                names[source] = try input.label(String(input.rest))
            } else if !input.rest.isEmpty {
                throw input.error("Expected as followed by a participant name")
            }
            return
        }
        let dashed = input.rest.hasPrefix("--")
        let arrow = input.take("-->>") || input.take("->>")
        guard arrow || input.take("-->") || input.take("->") else {
            throw input.error("Expected a sequence message or participant")
        }
        let target = try participant(&input)
        guard input.take(":") else { throw input.error("Expected : before the message") }
        guard messages.count < 256 else { throw input.error("Too many messages (maximum 256)") }
        let prefix = numbered ? "\(messages.count + 1). " : ""
        let text = try input.label(String(input.rest))
        messages.append(Message(source: source, target: target, dashed: dashed, arrow: arrow, label: prefix + text))
    }

    private mutating func participant(_ input: inout Statement) throws(ParseError) -> Int {
        let id = try input.identifier()
        if let index = ids[id] { return index }
        guard names.count < 128 else { throw input.error("Too many participants (maximum 128)") }
        ids[id] = names.count
        try names.append(input.label(id))
        return names.count - 1
    }
}
