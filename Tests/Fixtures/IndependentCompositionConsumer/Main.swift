import TerminalUIEngine

/// Combines the production author implementations copied into this ordinary SwiftPM target.
@MainActor
private final class Composition: TerminalApplication {
    let host: TerminalHost
    var tab = "document"
    var selected = "a"
    var opened: String?
    var preferredSize: Int?
    var modal = false

    init(host: TerminalHost) { self.host = host }

    func view() -> Element {
        let tabs = [Tab(id: "document", title: "Document"), Tab(id: "preview", title: "Preview")]
        let header = TabsWidget(id: "tabs", tabs: tabs, selection: tab, headerShortcutHints: [:])
        let outline = Outline(title: "Workspace", hasHeader: true, minimumHeaderWidth: header.selectedLabelWidth)
        let paragraph = TextSurface(content: .paragraph(.styled([
            TextSpan((0 ..< 30).map { "Selectable row \($0)" }.joined(separator: "\n"), role: .accent),
        ])))
        let rowContent = [
            ListRow(id: "a", title: "First item", activationID: "open-a"),
            ListRow(id: "b", title: "Second item", activationID: "open-b"),
            ListRow(id: "modal", title: "Open modal", activationID: "behind-modal"),
        ]
        let list = ListSurface(rows: rowContent, selection: selected, checkedIDs: nil, axis: .vertical,
                               lineLimit: 1, rowSpacing: 0)
        let document = Element.column([
            .retainedSurface(list, id: "list", focusable: true, scrollable: true).height(.fixed(3)),
            .retainedSurface(DividerSurface()).width(.fill()),
            .scrollView(id: "scroll", content: .retainedSurface(paragraph).textSelection(), showsScrollbar: true)
                .height(.fill()),
        ])
        let pane = Element.layout(outline, children: [
            .custom(header).focusable(false), tab == "document" ? document : .text("Preview page"),
        ]).decorated(outline.decoration, focusesDescendantOnPress: true)
            .focusDelegating(toChild: 0, fallbackKeys: [.left, .right], onPress: true) { action, id in
                if case let .selectionChanged(control, _) = action { return control == id }
                return false
            }
            .layoutSizing(width: .flexible(minimum: 24), height: .flexible())
            .resizable(id: "pane", edge: .trailing, preferredSize: preferredSize ?? 32,
                       handle: Outline.resizeHandle(edge: .trailing, visible: true)) { self.preferredSize = $0 }
        let row = Element.layout(ResizableRow(), children: [
            pane, .panel(title: "Peer", content: .paragraph("Peer content")).layoutSizing(width: .flexible(minimum: 20), height: .flexible()),
        ]).height(.fill())
        let status = "Selected: \(selected) | Opened: \(opened ?? "-") | Width: \(preferredSize.map(String.init) ?? "-")"
        return Element.column([row, .statusBar(status)]).overlay(modal
            ? .dialog(id: "scope", title: "Modal scope", content: .button("Dismiss", id: "dismiss")) : nil)
    }

    func handle(_ action: UIAction) {
        switch action {
        case let .selectionChanged("tabs", value): tab = value
        case let .selectionChanged("list", value):
            selected = value
            if value == "modal" { modal = true }
        case .activated("open-a"): opened = "a"
        case .activated("open-b"): opened = "b"
        case .activated("behind-modal"): opened = "invalid"
        case .dismissRequested("scope"), .activated("dismiss"): modal = false
        case .unhandledKey(.controlC): host.stop()
        default: break
        }
    }
}

// This layout chooses the stack policy and forwards the typed resize negotiation.
// It has no access to the retained allocation, scene, or the component implementations.
private struct ResizableRow: ResizableElementLayout {
    private let stack = StackLayout(axis: .horizontal, spacing: 1)
    let resizesVertically = false

    func sizing(subviews: [LayoutSubview]) -> (width: LayoutPreference, height: LayoutPreference) {
        stack.sizing(subviews: subviews)
    }

    func sizeThatFits(_ proposal: LayoutProposal, subviews: [LayoutSubview]) -> WidgetSize {
        stack.sizeThatFits(proposal, subviews: subviews)
    }

    func placeSubviews(in size: WidgetSize, subviews: [LayoutSubview]) -> [LayoutPlacement] {
        stack.placeSubviews(in: size, subviews: subviews)
    }

    func planResize(_ proposal: LayoutProposal, subviews: [LayoutSubview], alignment: Alignment?,
                    constraints: LayoutResizeConstraints) -> ResizableLayoutPlacement {
        stack.planResize(proposal, subviews: subviews, alignment: alignment, constraints: constraints)
    }
}

@main
struct Main {
    @MainActor static func main() async throws {
        let host = TerminalHost(configuration: .init(colorCapability: .none, mouseEnabled: true, copyOnSelect: true))
        try await host.run(Composition(host: host))
    }
}
