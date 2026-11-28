/// Drawing implementations for leaf elements.
struct BuiltInPainters {
    let text: TextPainter
    let button = ButtonPainter()
    let divider = DividerPainter()
    let field: FieldPainter
    let list: ListPainter
    let table: TablePainter
    let custom: CustomWidgetPainter
}
