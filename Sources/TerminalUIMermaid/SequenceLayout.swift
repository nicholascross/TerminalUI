import TerminalUICore

extension SequenceDiagram {
    func layout(width availableWidth: Int, resources: SurfaceResources) -> DiagramPlan? {
        let inset = ((boundaries.map(\.depth).max() ?? -1) + 1) * 2
        let width = availableWidth - 2 * inset
        guard width > 0, width >= 3 * names.count else { return nil }
        let titles = boundaries.map { resources.wrap($0.title, width: availableWidth - 4 * $0.depth - 4) }
        let titleWidth = zip(boundaries, titles).map { $0.depth * 4 + $1.width + 4 }.max() ?? 0
        guard titleWidth <= availableWidth else { return nil }
        let natural = messages.map { resources.wrap($0.label, width: nil) }
        for compact in [false, true] {
            let padding = compact ? 1 : 2
            let gap = compact ? 1 : 4
            let cap = (width + gap) / names.count - gap - 2 * padding
            if compact, cap < 1 { return nil }
            let headers = names.map { resources.wrap($0, width: compact ? cap : nil) }
            let widths = headers.map { $0.width + padding * 2 }
            let headerHeight = (headers.map(\.lines.count).max() ?? 1) + 2
            guard let (positions, columns) = positions(widths: widths, gap: gap, messages: natural, limit: compact ? width : nil),
                  columns <= width else { continue }
            let totalWidth = max(columns + inset * 2, titleWidth)
            var rows = headerHeight
            var messageRows: [Int] = []
            var boundaryRows: [Int] = []
            var labels: [WrappedText] = []
            for index in 0 ... messages.count {
                while boundaryRows.count < boundaries.count, boundaries[boundaryRows.count].beforeMessage == index {
                    let count = max(1, titles[boundaryRows.count].lines.count)
                    boundaryRows.append(rows)
                    rows += count
                }
                guard index < messages.count else { break }
                messageRows.append(rows)
                let message = messages[index]
                let left = min(positions[message.source], positions[message.target])
                let right = message.source == message.target
                    ? (message.source + 1 < names.count ? positions[message.source + 1] : columns)
                    : max(positions[message.source], positions[message.target])
                let available = right - left - 2
                let label = natural[index].width <= available ? natural[index] : resources.wrap(message.label, width: available)
                guard label.width <= available else { return nil }
                labels.append(label)
                rows += label.lines.count + (message.source == message.target ? 3 : 1)
            }
            guard var plan = DiagramPlan(width: totalWidth, height: rows) else { return nil }
            let centers = positions.map { $0 + (totalWidth - columns) / 2 }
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
            drawMessages(labels, centers: centers, rows: messageRows, in: &plan)
            drawBoundaries(titles, rows: boundaryRows, in: &plan)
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

    private func drawMessages(_ labels: [WrappedText], centers: [Int], rows: [Int], in plan: inout DiagramPlan) {
        for (index, message) in messages.enumerated() {
            var row = rows[index]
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
            } else {
                let shaft = String(repeating: bar, count: right - left - 1)
                plan.write(shaft, at: left + 1, row, role: .accent)
                plan.write(source < target ? "├" : "┤", at: source, row, role: .accent)
                if message.arrow {
                    plan.write(source < target ? "▶" : "◀", at: target + (source < target ? -1 : 1), row, role: .accent)
                } else {
                    plan.write(source < target ? "┤" : "├", at: target, row, role: .accent)
                }
            }
        }
    }

    private func drawBoundaries(_ titles: [WrappedText], rows: [Int], in plan: inout DiagramPlan) {
        var starts: [Int] = []
        for (index, boundary) in boundaries.enumerated() {
            let left = boundary.depth * 2
            let right = plan.size.width - left - 1
            let row = rows[index]
            let corners: (String, String)
            if boundary.keyword == .end || boundary.keyword == .else {
                for inner in (starts.removeLast() + 1) ..< row {
                    plan.write("│", at: left, inner, role: .border)
                    plan.write("│", at: right, inner, role: .border)
                }
            }
            if boundary.keyword != .end { starts.append(row) }
            switch boundary.keyword {
            case .end: corners = ("└", "┘")
            case .else: corners = ("├", "┤")
            case .alt, .opt, .loop: corners = ("┌", "┐")
            }
            let rule = String(repeating: "─", count: right - left - 1)
            plan.write(corners.0 + rule + corners.1, at: left, row, role: .border)
            for (offset, line) in titles[index].lines.enumerated() where boundary.keyword != .end {
                if offset > 0 {
                    plan.write(String(repeating: " ", count: right - left - 1), at: left + 1, row + offset)
                }
                plan.write(" " + line + " ", at: left + 1, row + offset, role: .heading)
            }
        }
    }
}
