import TerminalUICore

extension SequenceDiagram {
    func layout(width: Int, resources: SurfaceResources) -> DiagramPlan? {
        guard width >= 3 * names.count else { return nil }
        let natural = messages.map { resources.wrap($0.label, width: nil) }
        for compact in [false, true] {
            let padding = compact ? 1 : 2
            let gap = compact ? 1 : 4
            let cap = (width + gap) / names.count - gap - 2 * padding
            if compact, cap < 1 { return nil }
            let headers = names.map { resources.wrap($0, width: compact ? cap : nil) }
            let widths = headers.map { $0.width + padding * 2 }
            let headerHeight = (headers.map(\.lines.count).max() ?? 1) + 2
            guard let (centers, columns) = positions(widths: widths, gap: gap, messages: natural, limit: compact ? width : nil),
                  columns <= width else { continue }
            var rows = headerHeight
            var labels: [WrappedText] = []
            for (index, message) in messages.enumerated() {
                let left = min(centers[message.source], centers[message.target])
                let right = message.source == message.target
                    ? (message.source + 1 < names.count ? centers[message.source + 1] : columns)
                    : max(centers[message.source], centers[message.target])
                let available = right - left - 2
                let label = natural[index].width <= available ? natural[index] : resources.wrap(message.label, width: available)
                guard label.width <= available else { return nil }
                labels.append(label)
                rows += label.lines.count + (message.source == message.target ? 3 : 1)
            }
            guard var plan = DiagramPlan(width: columns, height: rows) else { return nil }
            for index in names.indices {
                plan.box(
                    headers[index],
                    shape: .rectangle,
                    column: centers[index] - widths[index] / 2,
                    row: 0,
                    width: widths[index],
                    height: headerHeight,
                )
                plan.write("┬", at: centers[index], headerHeight - 1, role: .border)
                for row in headerHeight ..< rows {
                    plan.write("│", at: centers[index], row, role: .muted)
                }
            }
            drawMessages(labels, centers: centers, start: headerHeight, in: &plan)
            return plan
        }
        return nil
    }

    /// Reserve space for each lifeline first, then use remaining columns for
    /// messages. A self-message uses the gap to the right of its participant.
    private func positions(widths: [Int], gap: Int, messages labels: [WrappedText], limit: Int?) -> ([Int], Int)? {
        var centers = [widths[0] / 2]
        for index in 1 ..< names.count {
            let separation = widths[index - 1] - widths[index - 1] / 2 + gap + widths[index] / 2
            centers.append(centers[index - 1] + max(4, separation))
        }
        let last = widths.count - 1
        let hasLoop = messages.contains { $0.source == last && $0.target == last }
        var columns = centers[last] + max(hasLoop ? 4 : 0, widths[last] - widths[last] / 2)
        if let limit, columns > limit { return nil }
        for (index, message) in messages.enumerated() {
            let left = min(message.source, message.target)
            let right = max(left + 1, message.source, message.target)
            let current = (right == names.count ? columns : centers[right]) - centers[left]
            let desired = labels[index].width + 3
            let extra = min(max(0, desired - current), limit.map { $0 - columns } ?? desired)
            for participant in right ..< names.count {
                centers[participant] += extra
            }
            columns += extra
        }
        return (centers, columns)
    }

    private func drawMessages(_ labels: [WrappedText], centers: [Int], start: Int, in plan: inout DiagramPlan) {
        var row = start
        for (index, message) in messages.enumerated() {
            let source = centers[message.source], target = centers[message.target]
            let left = min(source, target), right = max(source, target)
            for line in labels[index].lines {
                let column = source == target ? left + 2 : left + 1 + (right - left - 1 - CellWidth.length(of: line)) / 2
                plan.write(line, at: column, row)
                row += 1
            }
            let bar = message.dashed ? "╌" : "─"
            if source == target {
                plan.write("├" + bar + bar + "┐", at: source, row, role: .accent)
                plan.write(message.dashed ? "┊" : "│", at: source + 3, row + 1, role: .accent)
                plan.write((message.arrow ? "◀" : bar) + bar + "┘", at: source + 1, row + 2, role: .accent)
                row += 3
            } else {
                let shaft = String(repeating: bar, count: right - left - 1)
                plan.write(shaft, at: left + 1, row, role: .accent)
                plan.write(source < target ? "├" : "┤", at: source, row, role: .accent)
                if message.arrow {
                    plan.write(source < target ? "▶" : "◀", at: target + (source < target ? -1 : 1), row, role: .accent)
                } else {
                    plan.write(source < target ? "┤" : "├", at: target, row, role: .accent)
                }
                row += 1
            }
        }
    }
}
