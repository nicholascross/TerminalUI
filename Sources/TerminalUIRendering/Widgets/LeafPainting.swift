import TerminalUICore
import TerminalUILayoutEngine

extension FramePainter {
    func paintLeaf(
        _ node: LayoutNode, context: ElementPaintContext, canvas: inout Canvas,
    ) {
        switch context.element.kind {
        case let .text(text):
            painters.text.draw(text, node: node, context: context, canvas: &canvas)
        case let .button(title, id):
            painters.button.draw(title, id: id, context: context, canvas: &canvas)
        case let .field(id, value, placeholder, multiline):
            let content = FieldPainter.Content(id: id, value: value, placeholder: placeholder, multiline: multiline)
            painters.field.draw(content, node: node, context: context, state: &states[content.stateKey], canvas: &canvas)
        case let .list(id, rows, selection):
            let key = WidgetStateKey(.list, id)
            painters.list.draw(rows, selection: selection, node: node, context: context,
                               stateID: key, state: &states[key], canvas: &canvas)
        case let .table(id, columns, rows, selection, bordered):
            let content = TablePainter.Content(id: id, columns: columns, rows: rows, selection: selection, bordered: bordered)
            painters.table.draw(content, node: node, context: context, state: &states[content.stateKey], canvas: &canvas)
        case let .custom(widget):
            UIEvaluationPhase.perform("painting") { painters.custom.draw(widget, context: context, canvas: &canvas) }
        case .divider:
            painters.divider.draw(context: context, canvas: &canvas)
        case .spacer: break
        case .component, .boundary, .container:
            preconditionFailure("Expected an element without children")
        }
    }
}
