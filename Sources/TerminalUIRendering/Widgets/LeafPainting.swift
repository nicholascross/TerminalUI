import TerminalUICore
import TerminalUILayoutEngine

extension FramePainter {
    func paintLeaf(
        _ node: LayoutNode, context: ElementPaintContext, canvas: inout Canvas,
    ) {
        switch context.element.kind {
        case let .surface(surface):
            let placed = placement.surface(surface, of: node, size: context.content.size)
            node.publishSurfaceInput(placed.input)
            placed.draw(in: &canvas, context: context)
        case let .custom(widget):
            context.draw(widget, in: &canvas)
        case .component, .boundary, .container:
            preconditionFailure("Expected a leaf that draws without local placement")
        }
    }
}
