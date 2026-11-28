import TerminalUICore

struct ButtonPainter {
    func draw(_ title: String, id: String, context: ElementPaintContext, canvas: inout Canvas) {
        let role: TextRole = context.element.textRole == .normal ? .action : context.element.textRole
        let focused = context.focusedID == id
        let text = "\(focused ? ">" : " ")[\(title)]\(context.active ? "" : " (disabled)")"
        context.write(text, row: 0, style: context.resolved(role, state: focused ? .focused : nil), canvas: &canvas)
    }
}
