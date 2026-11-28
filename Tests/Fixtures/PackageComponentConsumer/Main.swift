import TerminalUICore
import TerminalUIEngine

/// The verification script builds the unchanged implementation sources beside this fixture
/// in a separate module. The two roots differ only in which module supplies their components.
@main
struct PackageComponentConsumer {
    @MainActor static func main() {
        let builtIn = UIEngine(textSelectionEnabled: true)
        let relocated = UIEngine(textSelectionEnabled: true)
        let engines = [builtIn, relocated]
        var builtInSizes: [Int] = []
        var relocatedSizes: [Int] = []
        let roots = [
            root(relocated: false) { builtInSizes.append($0) },
            root(relocated: true) { relocatedSizes.append($0) },
        ]
        let width = 66, height = 20
        var lastFrame = builtIn.renderGrid(roots[0], width: width, height: height)
        precondition(lastFrame == relocated.renderGrid(roots[1], width: width, height: height))

        func checkFrames() {
            lastFrame = builtIn.repaintGrid(width: width, height: height)
            precondition(lastFrame == relocated.repaintGrid(width: width, height: height))
            precondition(builtIn.focusedID == relocated.focusedID)
            precondition(builtIn.metrics == relocated.metrics)
        }

        func key(_ key: KeyEvent, focus id: String, expects action: UIAction?) {
            for (engine, root) in zip(engines, roots) {
                precondition(engine.focus(id, in: root))
                precondition(engine.handle(key, in: root) == action)
            }
            checkFrames()
        }

        key(.enter, focus: "button", expects: .activated("button"))
        key(.end, focus: "editor", expects: nil)
        key(.character("!"), focus: "editor", expects: .textChanged("editor", "draft!"))
        key(.down, focus: "list", expects: .selectionChanged("list", "b"))
        key(.down, focus: "table", expects: .selectionChanged("table", "b"))
        key(.right, focus: "tabs", expects: .selectionChanged("tabs", "b"))
        key(.enter, focus: "menu", expects: .activated("a"))

        func mouse(_ event: MouseEvent, expects action: UIAction? = nil, copied text: String? = nil) {
            for engine in engines {
                var copy: String?
                engine.prepareMouseInput(width: width, height: height)
                let result = engine.handleMouseEvent(event, copySelection: { copy = $0 }, commit: { $0() })
                precondition(result.action == action)
                precondition(copy == text)
            }
            checkFrames()
        }

        mouse(.init(.press, column: 2, row: 1))
        mouse(.init(.release, column: 2, row: 1), expects: .activated("button"))

        let beforeWheel = lastFrame
        mouse(.init(.scrollDown, column: 2, row: 15))
        precondition(lastFrame != beforeWheel)
        mouse(.init(.press, column: 2, row: 15))
        mouse(.init(.drag, column: 5, row: 15))
        mouse(.init(.release, column: 5, row: 15), copied: "elec")

        // The external Outline supplies its decoration and the hit region. The shared
        // resizable layout handles live allocation and final release.
        let initial = lastFrame
        let edge = initial.lines[0].firstIndex(of: Character(builtIn.theme.borders.topRight))!
        let column = initial.lines[0].distance(from: initial.lines[0].startIndex, to: edge)
        mouse(.init(.press, column: column, row: 1))
        mouse(.init(.drag, column: column + 4, row: 1))
        precondition(initial != lastFrame)
        mouse(.init(.release, column: column + 4, row: 1))
        precondition(builtInSizes == [column + 5] && relocatedSizes == builtInSizes)
    }

    private static func root(relocated: Bool, onResize: @escaping @MainActor (Int) -> Void) -> Element {
        let tabs = [Tab(id: "a", title: "Alpha"), Tab(id: "b", title: "Beta")]
        let items = tabs.map { MenuItem(id: $0.id, title: $0.title) }
        let list = tabs.map { ListRow(id: $0.id, title: $0.title) }
        let rows = tabs.map { TableRow(id: $0.id, cells: [$0.title]) }
        let columns = [TableColumn("Name")]
        let document = (0 ..< 24).map { "Selectable 文 text \($0)" }.joined(separator: "\n")
        let spans = [TextSpan(document, role: .accent)]
        let button = relocated ? Element.surface(ButtonSurface(title: "Select"), id: "button", focusable: true)
            : .button("Select", id: "button")
        let editor = relocated ? Element.surface(EditorSurface(value: "draft", placeholder: "", multiline: false),
                                                  id: "editor", focusable: true, retainsState: true, stateVariant: false)
            : .textField(id: "editor", value: "draft")
        let listElement = relocated ? Element.surface(ListSurface(rows: list, selection: "a", checkedIDs: nil, axis: .vertical,
                                                                  lineLimit: 1, rowSpacing: 0),
                                                       id: "list", focusable: true, scrollable: true)
            : .list(id: "list", rows: list, selection: "a")
        let table = relocated ? Element.surface(TableSurface(columns: columns, rows: rows, selection: "a", bordered: false),
                                                 id: "table", focusable: true, scrollable: true)
            : .table(id: "table", columns: columns, rows: rows, selection: "a")
        let picker = relocated ? Element.custom(TabsWidget(id: "tabs", tabs: tabs, selection: "a"))
            : .segmentedPicker(id: "tabs", tabs: tabs, selection: "a")
        let bar = relocated ? Element.custom(MenuBarWidget(id: "menu", items: items, selection: "a", focusedItem: nil, compact: false))
            : .menuBar(id: "menu", items: items, selection: "a")
        let divider = relocated ? Element.surface(DividerSurface()) : .divider()
        let text = (relocated ? Element.surface(TextSurface(content: .paragraph(.styled(spans)))) : .paragraph(spans)).textSelection()
        let scroll = relocated ? Element.container(.init(layout: .fill, children: [text],
                                                         viewport: .init(id: "scroll", followsEnd: false, decoration: Scrollbar.decoration)))
            : .scrollView(id: "scroll", content: text, showsScrollbar: true)
        let children = [button, editor, listElement.height(.fixed(2)), table.height(.fixed(3)), picker, bar, divider, scroll.height(.fill())]
        let content = relocated ? Element.layout(RawStackLayout(axis: .vertical, spacing: 0), children: children) : .column(children)
        let panel: Element
        if relocated {
            let outline = Outline(title: "Controls", hasHeader: false, minimumHeaderWidth: 0)
            var container = ElementContainer(layout: .custom(outline), children: [content])
            container.decoration = .init(draw: outline.draw, finish: outline.joinStrokes)
            container.decorationInsets = .all(1)
            container.focusesDescendantOnPress = true
            panel = .container(container).resizingLayout(.init(id: "controls", edge: .trailing, minimum: 0, maximum: nil, preferredSize: 32),
                                                         handle: Outline.resizeHandle(edge: .trailing, visible: true), onResize: onResize)
        } else {
            panel = Element.panel(title: "Controls", content: content)
                .resizable(id: "controls", edge: .trailing, preferredSize: 32, onResize: onResize)
        }
        let childrenOfRow = [panel.width(.fill()), .text("Peer").width(.fill())]
        if relocated { return .layout(StackLayout(axis: .horizontal), children: childrenOfRow) }
        return .layout(TerminalUICore.StackLayout(axis: .horizontal), children: childrenOfRow)
    }
}
