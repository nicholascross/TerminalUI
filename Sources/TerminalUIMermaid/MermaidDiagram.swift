import TerminalUI
import TerminalUICore

/// A passive, width-aware flowchart or sequence diagram.
public struct MermaidDiagram: BuiltinView {
    public typealias Body = Never
    package let makeElement: () -> Element

    /// Displays the original source if parsing fails or the diagram cannot fit.
    public init(_ source: String) {
        makeElement = { .mermaidDiagram(source) }
    }

    public init(_ document: MermaidDocument) {
        makeElement = { .mermaidDiagram(document) }
    }
}

public extension Element {
    static func mermaidDiagram(_ source: String) -> Element {
        guard let document = try? MermaidDocument(source) else { return .paragraph(source) }
        return .mermaidDiagram(document)
    }

    static func mermaidDiagram(_ document: MermaidDocument) -> Element {
        .retainedSurface(DiagramSurface(document))
    }
}

private final class DiagramSurface: RetainedSurface {
    private let document: MermaidDocument
    private var last: (width: Int, plan: DiagramPlan)?

    init(_ document: MermaidDocument) {
        self.document = document
    }

    var measurementKey: AnyHashable? {
        document.source
    }

    func measure(_ context: SurfaceMeasurement, state _: Void) -> WidgetSize {
        layout(context.width, using: context.resources).size
    }

    func place(in context: SurfaceAllocation, state _: inout Void) -> DiagramPlan {
        layout(context.size.width, using: context.resources)
    }

    private func layout(_ width: Int, using resources: SurfaceResources) -> DiagramPlan {
        if let last, last.width == width { return last.plan }
        let plan: DiagramPlan? = switch document.diagram {
        case let .flow(chart): chart.layout(width: width, resources: resources)
        case let .sequence(sequence): sequence.layout(width: width, resources: resources)
        }
        let result = plan ?? DiagramPlan(source: resources.wrap(document.source, width: width), width: width)
        last = (width, result)
        return result
    }
}
