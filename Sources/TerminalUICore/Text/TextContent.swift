import Foundation

/// Supplies the text behind cell source ranges and determines whether a selection survives a rebuild.
package protocol SelectableTextSource {
    func hasSameSource(as other: any SelectableTextSource) -> Bool
    func text(in range: Range<Int>) -> String?
}

/// Text presented by a leaf and the byte source addressed by selections on that text.
package enum TextContent {
    package enum Paragraph {
        case plain(String)
        case styled([TextSpan])
    }

    case line(String)
    case paragraph(Paragraph)

    package static func firstLine(of text: String) -> String {
        String(text.prefix(100000).prefix { $0 != "\n" && $0 != "\r" && $0 != "\r\n" })
    }

    /// Text layout entries retain span indices, so measuring and reusing a layout also depend on segmentation.
    package func hasSameLayout(as other: Self) -> Bool {
        switch (self, other) {
        case let (.line(a), .line(b)):
            return a == b
        case let (.paragraph(.plain(a)), .paragraph(.plain(b))):
            return a.utf8.elementsEqual(b.utf8)
        case let (.paragraph(.styled(a)), .paragraph(.styled(b))):
            return Self.sameSpans(a, b)
        default:
            return false
        }
    }

    /// A paragraph selection survives restyling and span changes when the source bytes are unchanged.
    package func hasSameSource(as other: Self) -> Bool {
        switch (self, other) {
        case let (.line(a), .line(b)), let (.paragraph(.plain(a)), .paragraph(.plain(b))):
            return a.utf8.elementsEqual(b.utf8)
        case let (.paragraph(.styled(a)), .paragraph(.styled(b))):
            return Self.sameSpans(a, b) || a.lazy.flatMap { $0.text.utf8 }.elementsEqual(b.lazy.flatMap { $0.text.utf8 })
        case let (.paragraph(.plain(text)), .paragraph(.styled(spans))), let (.paragraph(.styled(spans)), .paragraph(.plain(text))):
            return text.utf8.elementsEqual(spans.lazy.flatMap { $0.text.utf8 })
        default:
            return false
        }
    }

    private static func sameSpans(_ a: [TextSpan], _ b: [TextSpan]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { $0.text.utf8.elementsEqual($1.text.utf8) }
    }

    package func text(in range: Range<Int>) -> String? {
        switch self {
        case let .line(text), let .paragraph(.plain(text)):
            return String(bytes: text.utf8.dropFirst(range.lowerBound).prefix(range.count), encoding: .utf8)
        case let .paragraph(.styled(spans)):
            var text = ""
            var offset = 0
            for span in spans {
                let bytes = span.text.utf8
                let end = offset + bytes.count
                let lower = max(offset, range.lowerBound)
                let upper = min(end, range.upperBound)
                if lower < upper {
                    let selected = bytes.dropFirst(lower - offset).prefix(upper - lower)
                    guard let fragment = String(bytes: selected, encoding: .utf8) else { return nil }
                    text += fragment
                }
                if end >= range.upperBound { break }
                offset = end
            }
            return text
        }
    }
}
