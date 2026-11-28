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
    package func sizeThatFits(width: Int) -> WidgetSize { measureAtWidth?(width) ?? measure(LayoutProposal(width: width)) }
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
    func sizing(subviews: [LayoutSubview]) -> (width: LayoutPreference, height: LayoutPreference)
    func sizeThatFits(_ proposal: LayoutProposal, subviews: [LayoutSubview]) -> WidgetSize
    func placeSubviews(in size: WidgetSize, subviews: [LayoutSubview]) -> [LayoutPlacement]
    func placeSubviews(in size: WidgetSize, subviews: [LayoutSubview], alignment: Alignment?) -> [LayoutPlacement]
}

public extension ElementLayout {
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
    /// Every visible slot is assigned a rectangle, possibly of zero size.
    var placesAllVisibleChildren: Bool { get }
    var measurementKey: AnyHashable? { get }
    func sizeThatFits(width: Int, subviews: [LayoutSubview]) -> WidgetSize
    func sizing(subviews: [LayoutSubview], insets: Insets) -> (width: LayoutPreference, height: LayoutPreference)
}

package extension ContainerLayout {
    var preservesChildSlots: Bool { false }
    var usesRawChildSizing: Bool { false }
    var hasOrderedDisjointPlacements: Bool { false }
    var placesAllVisibleChildren: Bool { false }
    var measurementKey: AnyHashable? { nil }
    func sizeThatFits(width: Int, subviews: [LayoutSubview]) -> WidgetSize {
        sizeThatFits(LayoutProposal(width: width), subviews: subviews)
    }
    func sizing(subviews: [LayoutSubview], insets: Insets) -> (width: LayoutPreference, height: LayoutPreference) {
        sizing(subviews: subviews)
    }
}

/// A layout can opt into the engine's resize capture by returning a shared plan and allocation.
package protocol ResizableElementLayout: ElementLayout {
    var resizesVertically: Bool { get }
    func planResize(
        _ proposal: LayoutProposal, subviews: [LayoutSubview], alignment: Alignment?,
        panels: [Int: StackChildResize], previous: StackResizeAllocation?,
    ) -> (size: WidgetSize, placements: [LayoutPlacement], resize: StackResizeAllocation?)
}
