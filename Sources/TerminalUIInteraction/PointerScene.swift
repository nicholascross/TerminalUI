import TerminalUICore

/// Operations needed for synchronous pointer routing. The scene retains placement and traversal.
package protocol PointerScene {
    func press(at mouse: MouseEvent, focusedID: String?, theme: Theme, allowsResize: Bool) -> PointerPress
    func release(at mouse: MouseEvent, focusedID: String?, theme: Theme) -> PointerRecipient?
    func wheel(at mouse: MouseEvent, focusedID: String?, theme: Theme,
               respond: (PointerRecipient) -> InteractionOutcome?,
               scroll: (PointerScroll) -> InteractionOutcome) -> InteractionOutcome
}

/// Equality is scoped to a live occurrence and its component-local target.
package struct PointerMatch: Equatable {
    private let owner: AnyObject
    private let item: String
    private let modal: String?
    package let isLive: (() -> Bool)?

    package init(owner: AnyObject, item: String, modal: String?, isLive: (() -> Bool)? = nil) {
        self.owner = owner
        self.item = item
        self.modal = modal
        self.isLive = isLive
    }

    package static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.owner === rhs.owner && lhs.item == rhs.item && lhs.modal == rhs.modal
    }
}

package struct PointerDamage {
    package let apply: (_ needsLayout: Bool) -> Void

    package init(_ apply: @escaping (Bool) -> Void) { self.apply = apply }
}

package struct PointerRecipient {
    package let surface: SurfaceElement
    package let submitID: String?
    package let local: MouseEvent
    package let size: WidgetSize
    package let geometry: SurfaceInputGeometry?
    package let hit: SurfaceHit?
    package let match: PointerMatch?
    package let damage: PointerDamage

    package init(surface: SurfaceElement, submitID: String?, local: MouseEvent, size: WidgetSize,
                 geometry: SurfaceInputGeometry?, hit: SurfaceHit?, match: PointerMatch?, damage: PointerDamage) {
        self.surface = surface
        self.submitID = submitID
        self.local = local
        self.size = size
        self.geometry = geometry
        self.hit = hit
        self.match = match
        self.damage = damage
    }
}

package enum PointerPress {
    case ignored
    case focusGroup(String?)
    case surface(PointerRecipient, focus: String?, delegate: String?, keepFocus: Bool, capture: () -> any PointerSurfaceOwner)
    case select(any PointerSelectionSource, anchor: Range<Int>)
    case resize(any PointerResize)
}

/// A scroll step resolved in the appropriate enclosing viewport's units.
package struct PointerScroll {
    package let key: WidgetStateKey
    package let offset: Int
    package let suppressingRevealIn: Set<WidgetStateKey>
    package let damage: PointerDamage

    package init(key: WidgetStateKey, offset: Int, suppressingRevealIn: Set<WidgetStateKey>, damage: PointerDamage) {
        self.key = key
        self.offset = offset
        self.suppressingRevealIn = suppressingRevealIn
        self.damage = damage
    }
}

/// The component's capture owner, checked against the current published scene.
package protocol PointerSurfaceOwner: AnyObject {
    var damage: PointerDamage { get }
    var canRestoreState: Bool { get }
    func placement(scroll: @escaping (Int) -> Bool) -> CapturedPointerPlacement?
    func local(_ mouse: MouseEvent) -> MouseEvent
    func scroll(by rows: Int) -> PointerScroll?
}

package protocol PointerSelectionSource: AnyObject {
    func reconcile() -> Bool
    func endpoint(at mouse: MouseEvent) -> Range<Int>?
    func text(in range: Range<Int>) -> String?
    func highlight(_ range: Range<Int>?)
    func scroll(at mouse: MouseEvent, wheelRows: Int?) -> PointerScroll?
}

package protocol PointerResize: AnyObject {
    func isValid() -> Bool
    func update(at mouse: MouseEvent) -> InteractionOutcome
    func cancel() -> InteractionOutcome
}
