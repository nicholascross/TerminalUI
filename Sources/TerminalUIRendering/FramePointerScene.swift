import TerminalUICore
import TerminalUIInteraction
import TerminalUILayoutEngine

/// Published input facts for one resolved frame. Traversal stays with the scene owner.
final class FramePointerScene: PointerScene {
    let root: LayoutNode
    let navigation: Element
    let modalID: String?
    private let cells: [Int: [Int: SelectableCell]]
    private let statistics: RenderingStatistics
    private unowned let renderer: FrameRenderer

    init(root: LayoutNode, navigation: Element, modalID: String?, cells: [Int: [Int: SelectableCell]] = [:],
         statistics: RenderingStatistics, renderer: FrameRenderer) {
        self.root = root
        self.navigation = navigation
        self.modalID = modalID
        self.cells = cells
        self.statistics = statistics
        self.renderer = renderer
    }

    func press(at mouse: MouseEvent, focusedID: String?, theme: Theme, allowsResize: Bool) -> PointerPress {
        guard renderer.geometry === self else { return .ignored }
        let path = hitPath(at: mouse)
        let modal = modalID
        guard admitsInput(path, modal: modal) else { return .ignored }
        if !mouse.shift, !mouse.alt, !mouse.control {
            if allowsResize, let resize = resize(at: mouse, along: path, focusedID: focusedID, theme: theme) {
                return .resize(resize)
            }
            if let cell = cells[mouse.row]?[mouse.column], let owner = path.last, ObjectIdentifier(owner) == cell.owner,
               owner.element.textSource != nil {
                return .select(FrameSelection(owner: owner, path: path, renderer: renderer), anchor: cell.source)
            }
        }
        guard let index = path.lastIndex(where: { isControl($0.element) }), path[index].mouse?.enabled == true else {
            return .ignored
        }
        let owner = path[index]
        guard let recipient = recipient(for: owner, mouse: mouse, focusedID: focusedID, theme: theme, modal: modal, pressPath: path.prefix(through: index)) else {
            let controls = renderer.tree.focusables(owner.navigationProjection(of: owner.element) ?? owner.element)
            return .focusGroup(controls.contains(where: { $0.0 == focusedID }) ? nil : controls.first?.0)
        }
        let group = path.dropLast().last
        var delegate: String?
        if let group, let policy = group.element.focusDelegation, policy.requestsFocusOnPress,
           group.children.indices.contains(policy.childIndex), group.children[policy.childIndex] === owner,
           recipient.hit != nil {
            delegate = owner.element.controlID
        }
        let keepFocus = delegate != nil && (group.map { renderer.tree.containsFocus($0.element, id: focusedID) } ?? false)
        let ownerPath = path.prefix(through: index)
        return .surface(recipient, focus: owner.element.focusableControlID, delegate: delegate, keepFocus: keepFocus) { [unowned renderer] in
            renderer.capture(owner, along: Array(ownerPath))
        }
    }

    func release(at mouse: MouseEvent, focusedID: String?, theme: Theme) -> PointerRecipient? {
        guard renderer.geometry === self else { return nil }
        let path = hitPath(at: mouse)
        let modal = modalID
        guard admitsInput(path, modal: modal), let owner = path.last(where: { isControl($0.element) }) else { return nil }
        return recipient(for: owner, mouse: mouse, focusedID: focusedID, theme: theme, modal: modal)
    }

    func wheel(at mouse: MouseEvent, focusedID: String?, theme: Theme, respond: (PointerRecipient) -> InteractionOutcome?,
               scroll: (PointerScroll) -> InteractionOutcome) -> InteractionOutcome {
        guard renderer.geometry === self else { return .unchanged }
        let path = hitPath(at: mouse)
        let modal = modalID
        guard admitsInput(path, modal: modal) else { return .unchanged }
        let rows = mouse.kind == .scrollUp ? -3 : 3
        for node in path.reversed() where node.mouse?.enabled == true {
            if let input = recipient(for: node, mouse: mouse, focusedID: focusedID, theme: theme, modal: modal),
               let response = respond(input) { return response }
            if let step = renderer.scroll(node, by: rows, along: path) { return scroll(step) }
        }
        return .unchanged
    }

    func hitPath(at mouse: MouseEvent) -> [LayoutNode] {
        var path: [LayoutNode] = []
        func visit(_ node: LayoutNode) -> Bool {
            guard let geometry = node.mouse, geometry.clip.contains(mouse) else { return false }
            path.append(node)
            if node.element.onlyTopmostChildReceivesInput {
                if let child = node.children.last { _ = visit(child) }
            } else if let published = node.publishedChildren {
                let point = MouseRect(column: mouse.column - published.origin.column, row: mouse.row - published.origin.row,
                                      width: 1, height: 1)
                let placement = published.placement
                let hits = placement.intersecting(point, checks: &statistics.metrics.hitPlacementChecks)
                for index in hits.reversed() {
                    if visit(placement.children[index].node) { break }
                }
            }
            return true
        }
        _ = visit(root)
        return path
    }

    private func isControl(_ element: Element) -> Bool {
        switch element.kind {
        case let .surface(surface): surface.acceptsPointerInput
        case let .container(container): container.viewport != nil || container.focusesDescendantOnPress || container.modalID != nil
        default: false
        }
    }

    private func hit(_ node: LayoutNode, mouse: MouseEvent, focusedID: String?, theme: Theme) -> SurfaceHit? {
        guard let mouseGeometry = node.mouse else { return nil }
        let focused = focusedID != nil && focusedID == node.element.controlID
        return mouseGeometry.surface?.hit(at: mouse.translated(column: mouseGeometry.bounds.column, row: mouseGeometry.bounds.row),
                                         context: .init(size: mouseGeometry.bounds.size, focused: focused, theme: theme))
    }

    private func recipient(for node: LayoutNode, mouse: MouseEvent, focusedID: String?, theme: Theme,
                           modal: String?, pressPath: ArraySlice<LayoutNode>? = nil) -> PointerRecipient? {
        guard let geometry = node.mouse, geometry.enabled,
              case let .surface(surface) = node.element.kind, surface.acceptsPointerInput else { return nil }
        let local = mouse.translated(column: geometry.bounds.column, row: geometry.bounds.row)
        let hit = geometry.surface?.hit(at: local, context: .init(size: geometry.bounds.size,
            focused: focusedID != nil && focusedID == surface.id, theme: theme))
        let match: PointerMatch?
        if let hit, hit.matchesRelease, surface.id != nil {
            let occurrence = node.pointerOccurrence()
            let isLive: (() -> Bool)? = pressPath.map { path in
                { [weak renderer] in
                    guard let renderer, let scene = renderer.geometry, path.first === scene.root,
                          node.mouse?.enabled == true, node.isPointerOccurrence(occurrence),
                          scene.modalID == modal else { return false }
                    return zip(path, path.dropFirst()).allSatisfy { parent, child in
                        parent.mouse?.enabled == true && parent.admits(child)
                            && inputChildren(of: parent).contains { $0 === child }
                    }
                }
            }
            match = PointerMatch(owner: occurrence, item: hit.id, modal: modal, isLive: isLive)
        } else {
            match = nil
        }
        return PointerRecipient(surface: surface, submitID: node.element.submitID, local: local, size: geometry.bounds.size,
                                geometry: geometry.surface, hit: hit, match: match, damage: renderer.damage(at: node))
    }

    private func resize(at mouse: MouseEvent, along path: [LayoutNode], focusedID: String?, theme: Theme) -> FrameResize? {
        for node in path.reversed() {
            guard let geometry = node.mouse, let resize = geometry.resize,
                  let handle = resize.handles.first(where: { handle in
                      handle.bounds.contains(mouse) && path.contains { $0 === handle.target }
                  }), let request = handle.target.element.layoutResize else { continue }
            if handle.target.element.layoutResizeHandle?.prefersDescendantTargets == true,
               let descendant = path.last, descendant !== handle.target,
               hit(descendant, mouse: mouse, focusedID: focusedID, theme: theme) != nil { continue }
            return FrameResize(renderer: renderer, layout: node, target: handle.target, bounds: geometry.bounds,
                               index: handle.index, request: request, initial: resize.allocation, mouse: mouse)
        }
        return nil
    }

    /// Find the closest visible cell of the initiating source in terminal reading order.
    func endpoint(owner: LayoutNode, at mouse: MouseEvent) -> Range<Int>? {
        let owner = ObjectIdentifier(owner)
        if let cell = cells[mouse.row]?[mouse.column], cell.owner == owner { return cell.source }
        let cellLimit = 4096
        let targetRow = max(-1, min(cellLimit, mouse.row))
        let targetColumn = max(-1, min(cellLimit, mouse.column))
        var best: (distance: (Int, Int, Int), source: Range<Int>)?
        for (row, columns) in cells {
            let column = row > targetRow ? -1 : (row < targetRow ? cellLimit : targetColumn)
            for (position, cell) in columns where cell.owner == owner {
                let distance = (abs(row - targetRow), abs(position - column), row * cellLimit + position)
                if best.map({ distance < $0.distance }) ?? true { best = (distance, cell.source) }
            }
        }
        return best?.source
    }
}

private func inputChildren(of node: LayoutNode) -> ArraySlice<LayoutNode> {
    node.element.onlyTopmostChildReceivesInput ? node.children.suffix(1) : node.children[...]
}

private func admitsInput(_ path: [LayoutNode], modal: String?) -> Bool {
    guard let modal else { return !path.isEmpty }
    return path.contains { $0.element.modalID == modal }
}

extension FrameRenderer {
    func damage(at node: LayoutNode) -> PointerDamage {
        PointerDamage { [weak self, weak node] needsLayout in
            guard let self, let node else { return }
            if needsLayout { invalidateLayout(at: node) } else { repaint(.node(node)) }
        }
    }

    func capture(_ owner: LayoutNode, along path: [LayoutNode]) -> FrameSurfaceCapture {
        let capture = FrameSurfaceCapture(owner: owner, path: path, renderer: self)
        capturedSurface = capture
        return capture
    }

    func scroll(_ node: LayoutNode, by rows: Int, along path: [LayoutNode]) -> PointerScroll? {
        guard let key = node.element.scrollStateKey else { return nil }
        let viewport = states.viewport(for: key)
        let previous = viewport.offset
        let (requested, overflow) = previous.addingReportingOverflow(rows)
        let offset = min(viewport.resolved?.limit ?? 0, max(0, overflow ? Int.max : requested))
        guard offset != previous else { return nil }
        return PointerScroll(key: key, offset: offset,
                             suppressingRevealIn: Set(path.compactMap { $0.element.scrollStateKey }), damage: damage(at: node))
    }
}

final class FrameSurfaceCapture: PointerSurfaceOwner {
    private let owner: LayoutNode
    let path: [LayoutNode]
    private let occurrence: AnyObject
    private let viewports: [LayoutNode]
    private weak var renderer: FrameRenderer?

    init(owner: LayoutNode, path: [LayoutNode], renderer: FrameRenderer) {
        self.owner = owner
        self.path = path
        occurrence = owner.pointerOccurrence()
        viewports = path.dropLast().filter { $0.element.viewport != nil }
        self.renderer = renderer
    }

    var damage: PointerDamage { renderer?.damage(at: owner) ?? PointerDamage { _ in } }

    var canRestoreState: Bool {
        guard let renderer, path.first === renderer.sceneRoot, owner.isPointerOccurrence(occurrence) else { return false }
        return zip(path, path.dropFirst()).allSatisfy { parent, child in
            parent.children.contains { $0 === child }
        }
    }

    func placement(scroll: @escaping (Int) -> Bool) -> CapturedPointerPlacement? {
        guard let renderer, let scene = renderer.geometry, path.first === scene.root,
              let mouse = owner.mouse, mouse.enabled, owner.isPointerOccurrence(occurrence),
              admitsInput(path, modal: scene.modalID),
              zip(path, path.dropFirst()).allSatisfy({ parent, child in
                  parent.mouse != nil && parent.admits(child) && inputChildren(of: parent).contains { $0 === child }
              }) else { return nil }
        return CapturedPointerPlacement(bounds: mouse.bounds, clip: mouse.clip, geometry: mouse.surface, scroll: scroll)
    }

    func local(_ mouse: MouseEvent) -> MouseEvent {
        mouse.translated(column: owner.mouse?.bounds.column ?? 0, row: owner.mouse?.bounds.row ?? 0)
    }

    func scroll(by rows: Int) -> PointerScroll? {
        guard let renderer else { return nil }
        for viewport in viewports.reversed() {
            if let step = renderer.scroll(viewport, by: rows, along: path) { return step }
        }
        return nil
    }
}

final class FrameSelection: PointerSelectionSource {
    private var owner: LayoutNode
    private var declaration: Element
    private var viewports: [LayoutNode]
    private(set) var placementPath: [LayoutNode]
    private weak var renderer: FrameRenderer?

    init(owner: LayoutNode, path: [LayoutNode], renderer: FrameRenderer) {
        self.owner = owner
        declaration = owner.element
        viewports = path.filter { $0.element.viewport != nil }
        placementPath = path
        self.renderer = renderer
        renderer.selectionSource = self
    }

    func reconcile() -> Bool {
        guard let renderer, let root = renderer.sceneRoot else { return false }
        let retained = path(in: root) {
            $0 === owner && $0.element.visibilityID == declaration.visibilityID
                && $0.element.compositionPath == declaration.compositionPath
        }
        let target = retained ?? declaration.visibilityID.flatMap { id in
            guard let match = path(in: root, matching: { $0.element.visibilityID == id }), let leaf = match.last,
                  path(in: root, matching: { $0 !== leaf && $0.element.visibilityID == id }) == nil else { return nil }
            return match
        }
        let navigation = renderer.navigationRoot(for: root.element)
        guard let target, let node = target.last, admitsInput(target, modal: renderer.tree.modal(navigation)?.modalID),
              let source = declaration.textSource, let next = node.element.textSource, source.hasSameSource(as: next) else { return false }
        owner = node
        declaration = node.element
        viewports = target.filter { $0.element.viewport != nil }
        placementPath = target
        return true
    }

    func endpoint(at mouse: MouseEvent) -> Range<Int>? { renderer?.geometry?.endpoint(owner: owner, at: mouse) }

    func text(in range: Range<Int>) -> String? { owner.element.textSource?.text(in: range) }

    func highlight(_ range: Range<Int>?) {
        renderer?.textSelection = range.map { SelectableCell(owner: ObjectIdentifier(owner), source: $0) }
    }

    func scroll(at mouse: MouseEvent, wheelRows: Int?) -> PointerScroll? {
        guard let renderer, let bounds = owner.mouse?.bounds else { return nil }
        for viewport in viewports.reversed() {
            guard let clip = viewport.mouse?.clip, clip.height > 0 else { continue }
            let bottom = clip.row + clip.height
            let rows: Int
            if let wheelRows {
                rows = wheelRows
            } else if mouse.row < clip.row || (clip.height > 1 && mouse.row == clip.row) {
                rows = -1
            } else if mouse.row >= bottom || (clip.height > 1 && mouse.row == bottom - 1) {
                rows = 1
            } else {
                continue
            }
            let available = rows < 0 ? clip.row - bounds.row : bounds.row + bounds.height - bottom
            guard available > 0 else { continue }
            let delta = min(available, abs(rows)) * (rows < 0 ? -1 : 1)
            if let step = renderer.scroll(viewport, by: delta, along: viewports) { return step }
        }
        return nil
    }

    private func path(in node: LayoutNode, matching matches: (LayoutNode) -> Bool) -> [LayoutNode]? {
        guard node.element.isVisible, node.element.isEnabled else { return nil }
        if node.element.isTextSelectable, matches(node) { return [node] }
        for child in inputChildren(of: node) where node.admits(child) {
            if let found = path(in: child, matching: matches) { return [node] + found }
        }
        return nil
    }
}

private final class FrameResize: PointerResize {
    private weak var renderer: FrameRenderer?
    private let layout: LayoutNode
    private let target: LayoutNode
    private let bounds: MouseRect
    private let index: Int
    private let request: LayoutResize
    private let initial: StackResizeAllocation
    private let previous: StackResizeAllocation?
    private let start: Int
    private var lastSize: Int

    init(renderer: FrameRenderer, layout: LayoutNode, target: LayoutNode, bounds: MouseRect, index: Int,
         request: LayoutResize, initial: StackResizeAllocation, mouse: MouseEvent) {
        self.renderer = renderer
        self.layout = layout
        self.target = target
        self.bounds = bounds
        self.index = index
        self.request = request
        self.initial = initial
        previous = layout.resizeAllocation
        start = Self.coordinate(mouse, vertical: request.edge.vertical)
        lastSize = initial.sizes[index]
    }

    func isValid() -> Bool {
        guard let renderer, let scene = renderer.geometry, let geometry = layout.mouse,
              request.edge.vertical ? (geometry.bounds.row, geometry.bounds.height) == (bounds.row, bounds.height)
                  : (geometry.bounds.column, geometry.bounds.width) == (bounds.column, bounds.width),
              let resize = geometry.resize, resize.allocation.contract == initial.contract,
              let handle = resize.handles.first(where: { $0.index == index && $0.target === target }),
              target.element.layoutResize == request else { return false }
        let position = MouseEvent(.press, column: handle.bounds.column, row: handle.bounds.row)
        let path = scene.hitPath(at: position)
        return path.contains { $0 === layout } && path.contains { $0 === target }
            && admitsInput(path, modal: scene.modalID)
    }

    func update(at mouse: MouseEvent) -> InteractionOutcome {
        let displacement = Self.coordinate(mouse, vertical: request.edge.vertical) - start
        let startSize = initial.sizes[index]
        let requested = startSize + (request.edge.isEnd ? displacement : -displacement)
        var allocation = initial
        allocation.resize(index, to: requested)
        let size = allocation.sizes[index]
        if mouse.kind == .release, size != startSize {
            allocation.rememberSize(at: index)
            let notify = target.element.layoutResizeDidEnd.map { callback in { @MainActor in callback(size) } }
            return .resize(apply: { [weak renderer, layout, key = request.stateKey] in
                renderer?.applyResize(allocation, to: layout, preferred: (key, size)) == true
            }, notify: notify)
        }
        guard size != lastSize else { return .unchanged }
        lastSize = size
        return effect(size == startSize ? previous : allocation)
    }

    func cancel() -> InteractionOutcome { lastSize == initial.sizes[index] ? .unchanged : effect(previous) }

    private func effect(_ allocation: StackResizeAllocation?) -> InteractionOutcome {
        .resize { [weak renderer, layout] in renderer?.applyResize(allocation, to: layout) == true }
    }

    private static func coordinate(_ mouse: MouseEvent, vertical: Bool) -> Int {
        min(8192, max(-4096, vertical ? mouse.row : mouse.column))
    }
}
