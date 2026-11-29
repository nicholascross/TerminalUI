/// A size offered to a layout, in cells. A nil dimension asks for the ideal size.
public struct LayoutProposal: Hashable, Sendable {
    public let width: Int?
    public let height: Int?

    public init(width: Int? = nil, height: Int? = nil) {
        self.width = width.map { max(0, min(4096, $0)) }
        self.height = height.map { max(0, min(4096, $0)) }
    }
}

/// Sizing preferences used by negotiated containers; ordinary stacks retain their existing rules.
public enum LayoutPreference: Equatable, Sendable {
    case automatic
    case content
    case fixed(Int)
    case fit(maximum: Int)
    case flexible(minimum: Int = 0, maximum: Int? = nil, weight: Int = 1)
}

/// A child of a layout. Measurements are valid only during the current synchronous layout call.
public struct LayoutSubview {
    public var width: LayoutPreference { preferences?(false) ?? fixedWidth }
    public var height: LayoutPreference { preferences?(true) ?? fixedHeight }
    public let isSpacer: Bool
    private let fixedWidth: LayoutPreference
    private let fixedHeight: LayoutPreference
    private let preferences: ((Bool) -> LayoutPreference)?
    private let measure: (LayoutProposal) -> WidgetSize
    private let measureAtWidth: ((Int) -> WidgetSize)?

    public init(width: LayoutPreference, height: LayoutPreference, isSpacer: Bool = false,
                measure: @escaping (LayoutProposal) -> WidgetSize) {
        self.init(width: width, height: height, isSpacer: isSpacer, measureAtWidth: nil, measure: measure)
    }

    package init(width: LayoutPreference, height: LayoutPreference, isSpacer: Bool, measureAtWidth: ((Int) -> WidgetSize)?,
                 preferences: ((Bool) -> LayoutPreference)? = nil, measure: @escaping (LayoutProposal) -> WidgetSize) {
        fixedWidth = width
        fixedHeight = height
        self.preferences = preferences
        self.isSpacer = isSpacer
        self.measure = measure
        self.measureAtWidth = measureAtWidth
    }

    public func sizeThatFits(_ proposal: LayoutProposal) -> WidgetSize { measure(proposal) }

    /// Measure with the raw element sizing rules used by width-based parents.
    public func sizeThatFits(width: Int) -> WidgetSize { measureAtWidth?(width) ?? measure(LayoutProposal(width: width)) }
}

/// Placement of a visible child by index, relative to the container's content origin.
public struct LayoutPlacement: Equatable, Sendable {
    public let index: Int
    public let x: Int
    public let y: Int
    public let size: WidgetSize

    public init(index: Int, x: Int, y: Int, size: WidgetSize) {
        self.index = index
        self.x = max(0, min(4096, x))
        self.y = max(0, min(4096, y))
        self.size = size
    }
}

/// A pure layout strategy for ordinary elements. The engine owns drawing and interaction.
/// Children are composed in placement order. In overlapping regions, later placements take pointer precedence.
/// Implementations must not retain subviews or change application state during measurement/placement.
public protocol ElementLayout {
    /// Equal keys on the same layout type promise equivalent sizing and preferences for equivalent subviews.
    var measurementKey: AnyHashable? { get }
    /// Equal keys on the same layout type promise equivalent assignments for equivalent subviews and bounds.
    var placementKey: AnyHashable? { get }
    func sizing(subviews: [LayoutSubview]) -> (width: LayoutPreference, height: LayoutPreference)
    func sizeThatFits(_ proposal: LayoutProposal, subviews: [LayoutSubview]) -> WidgetSize
    func placeSubviews(in size: WidgetSize, subviews: [LayoutSubview]) -> [LayoutPlacement]
    func placeSubviews(in size: WidgetSize, subviews: [LayoutSubview], alignment: Alignment?) -> [LayoutPlacement]
}

public extension ElementLayout {
    var measurementKey: AnyHashable? { nil }
    var placementKey: AnyHashable? { nil }
    func sizing(subviews: [LayoutSubview]) -> (width: LayoutPreference, height: LayoutPreference) { (.content, .content) }
    func placeSubviews(in size: WidgetSize, subviews: [LayoutSubview], alignment: Alignment?) -> [LayoutPlacement] {
        placeSubviews(in: size, subviews: subviews)
    }
}

/// Lets a layout preserve declared child slots and define how its sizing participates in raw and negotiated parents.
package protocol ContainerLayout: ElementLayout {
    var preservesChildSlots: Bool { get }
    /// A width-based layout can opt into negotiation only when a resize plan is active.
    var usesRawChildSizing: Bool { get }
    /// Ordered, disjoint placements need no extra paint-order walk or overlap check.
    var hasOrderedDisjointPlacements: Bool { get }
    func sizeThatFits(width: Int, subviews: [LayoutSubview]) -> WidgetSize
    func sizing(subviews: [LayoutSubview], insets: Insets) -> (width: LayoutPreference, height: LayoutPreference)
}

package extension ContainerLayout {
    var preservesChildSlots: Bool { false }
    var usesRawChildSizing: Bool { false }
    var hasOrderedDisjointPlacements: Bool { false }
    func sizeThatFits(width: Int, subviews: [LayoutSubview]) -> WidgetSize {
        sizeThatFits(LayoutProposal(width: width), subviews: subviews)
    }
    func sizing(subviews: [LayoutSubview], insets: Insets) -> (width: LayoutPreference, height: LayoutPreference) {
        sizing(subviews: subviews)
    }
}

/// A one-axis layout can negotiate a child's live resize against its other assignments.
public protocol ResizableElementLayout: ElementLayout {
    var resizesVertically: Bool { get }
    func planResize(
        _ proposal: LayoutProposal, subviews: [LayoutSubview], alignment: Alignment?,
        constraints: LayoutResizeConstraints,
    ) -> ResizableLayoutPlacement
}

/// Resize relationships supplied to the layout for one assignment pass.
public struct LayoutResizeConstraints {
    /// Bounds and a preference expressed in the allocating layout's main-axis cells.
    public struct Request {
        public let edge: PanelResizeEdge
        public let limits: ClosedRange<Int>
        public let preferredSize: Int?
    }

    /// Sizes for the current assignment. The engine keeps the related gesture constraints.
    public struct Allocation {
        fileprivate let solution: StackResizeAllocation
        public var sizes: [Int] { solution.sizes }
    }

    private let panels: [Int: StackChildResize]
    private let previous: StackResizeAllocation?

    package init(panels: [Int: StackChildResize], previous: StackResizeAllocation?) {
        self.panels = panels
        self.previous = previous
    }

    public var requests: [Int: Request] {
        panels.mapValues { Request(edge: $0.edge, limits: $0.limits, preferredSize: $0.preferred) }
    }

    /// Applies preferences or a compatible live resize to a feasible baseline.
    /// Supply the budget after spacing, with sizes and policies in subview order.
    public func resolve(budget: Int, baseline: [Int], policies: [LayoutPreference]) -> Allocation? {
        guard !panels.isEmpty, (0 ... 4096).contains(budget), baseline.count == policies.count,
              panels.keys.allSatisfy(baseline.indices.contains) else { return nil }
        var remaining = budget
        for index in baseline.indices {
            let policy = policies[index]
            let size = baseline[index]
            guard size >= policy.minimumCells, size <= policy.maximumCells, size <= remaining,
                  panels[index]?.limits.contains(size) != false else { return nil }
            remaining -= size
        }
        var allocation = StackResizeAllocation(budget: budget, baseline: baseline, policies: policies, panels: panels)
        if let previous, previous.contract == allocation.contract {
            allocation = previous
        } else {
            allocation.applyPreferences()
        }
        return Allocation(solution: allocation)
    }
}

/// Child assignments and the feasible resize relationship resolved with those assignments.
public struct ResizableLayoutPlacement {
    public let size: WidgetSize
    public let placements: [LayoutPlacement]
    package let resize: StackResizeAllocation?

    public init(size: WidgetSize, placements: [LayoutPlacement], allocation: LayoutResizeConstraints.Allocation? = nil) {
        self.size = size
        self.placements = placements
        resize = allocation?.solution
    }
}
