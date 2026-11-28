/// The allocation policy used by the raw Element row and column APIs.
struct RawStackLayout: ContainerLayout, ResizableElementLayout {
    let axis: StackLayout.Axis
    let spacing: Int

    private struct Measurement: Hashable {
        let axis: StackLayout.Axis
        let spacing: Int
    }

    var measurementKey: AnyHashable? { Measurement(axis: axis, spacing: spacing) }
    var usesRawChildSizing: Bool { true }
    var hasOrderedDisjointPlacements: Bool { true }
    var placesAllVisibleChildren: Bool { true }
    var resizesVertically: Bool { axis == .vertical }

    func planResize(
        _ proposal: LayoutProposal, subviews: [LayoutSubview], alignment: Alignment?,
        panels: [Int: StackChildResize], previous: StackResizeAllocation?,
    ) -> (size: WidgetSize, placements: [LayoutPlacement], resize: StackResizeAllocation?) {
        StackLayout(axis: axis, spacing: spacing, alignment: alignment ?? .leading)
            .planResize(proposal, subviews: subviews, alignment: alignment, panels: panels, previous: previous)
    }

    func sizeThatFits(_ proposal: LayoutProposal, subviews: [LayoutSubview]) -> WidgetSize {
        let sizes = subviews.map { $0.sizeThatFits(proposal) }
        let gaps = max(0, sizes.count - 1) * min(4096, spacing)
        switch axis {
        case .vertical:
            return WidgetSize(width: sizes.map(\.width).max() ?? 0,
                              height: min(4096, sizes.reduce(0) { min(4096, $0 + $1.height) } + gaps))
        case .horizontal:
            return WidgetSize(width: min(4096, sizes.reduce(0) { min(4096, $0 + $1.width) } + gaps),
                              height: sizes.map(\.height).max() ?? 0)
        }
    }

    func placeSubviews(in size: WidgetSize, subviews: [LayoutSubview]) -> [LayoutPlacement] {
        placeSubviews(in: size, subviews: subviews, alignment: nil)
    }

    func placeSubviews(in size: WidgetSize, subviews children: [LayoutSubview], alignment: Alignment?) -> [LayoutPlacement] {
        guard !children.isEmpty else { return [] }
        let vertical = axis == .vertical
        let contentWidth = size.width, contentHeight = size.height
        let length = vertical ? contentHeight : contentWidth
        let gap = min(spacing, length)
        let available = max(0, length - min(length, gap * min(children.count - 1, length)))
        let sizes = allocate(children, length: available, width: contentWidth, vertical: vertical)
        var offset = 0
        return children.enumerated().map { index, child in
            let part = min(sizes[index], max(0, length - offset))
            let crossAvailable = vertical ? contentWidth : contentHeight
            let rule = vertical ? child.width : child.height
            let cross: Int
            switch rule {
            case let .fixed(value): cross = min(crossAvailable, max(0, value))
            case .content where alignment == nil: cross = crossAvailable
            case .fit, .content:
                let measured = child.sizeThatFits(LayoutProposal(width: vertical ? contentWidth : part))
                cross = min(crossAvailable, vertical ? measured.width : measured.height)
            default: cross = crossAvailable
            }
            let crossOffset = Alignment.offset(alignment, in: crossAvailable - cross)
            let start = offset
            offset += part + min(gap, max(0, length - offset - part))
            return if vertical {
                LayoutPlacement(index: index, x: crossOffset, y: start, size: WidgetSize(width: cross, height: part))
            } else {
                LayoutPlacement(index: index, x: start, y: crossOffset, size: WidgetSize(width: part, height: cross))
            }
        }
    }

    private func allocate(_ children: [LayoutSubview], length: Int, width: Int, vertical: Bool) -> [Int] {
        var remaining = length
        var sizes = Array(repeating: 0, count: children.count)
        var flexible: [(Int, Int)] = []
        var fitted: [Int] = []
        for (index, child) in children.enumerated() {
            let rule = vertical ? child.height : child.width
            switch rule {
            case let .flexible(_, _, weight): flexible.append((index, max(1, min(weight, 4096))))
            case let .fixed(value): sizes[index] = min(remaining, max(0, value)); remaining -= sizes[index]
            case .fit: fitted.append(index)
            case .automatic, .content:
                let measured = child.sizeThatFits(LayoutProposal(width: width))
                sizes[index] = min(remaining, vertical ? measured.height : measured.width)
                remaining -= sizes[index]
            }
        }
        for index in fitted {
            let measured = children[index].sizeThatFits(LayoutProposal(width: width))
            sizes[index] = min(remaining, vertical ? measured.height : measured.width)
            remaining -= sizes[index]
        }
        var weightLeft = flexible.reduce(0) { $0 + $1.1 }
        for (index, weight) in flexible {
            let size = weightLeft > 0 ? remaining * weight / weightLeft : 0
            sizes[index] = size; remaining -= size; weightLeft -= weight
        }
        return sizes
    }
}
