import TerminalUICore

private extension Flowchart.Edge {
    func line(horizontal: Bool) -> String {
        if dotted { return horizontal ? "╌" : "┊" }
        return horizontal ? "─" : "│"
    }
}

extension Flowchart {
    func layout(width: Int, resources: SurfaceResources) -> DiagramPlan? {
        guard width >= 3 else { return nil }
        let layers = layers()
        // Try full labels first. Only narrow labels when reducing padding alone is insufficient.
        let caps: [Int?] = [nil, nil] + [32, 24, 16, 12, 8, 6, 4].filter { $0 <= width - 2 }
        for (attempt, cap) in caps.enumerated() {
            let labels = nodes.map { resources.wrap($0.label, width: cap) }
            let captions = edges.map { $0.label.isEmpty ? nil : resources.wrap($0.label, width: cap) }
            let layout = FlowLayout(horizontal: horizontal, compact: attempt > 0, labels: labels, captions: captions)
            if let plan = layout.plan(layers, chart: self, width: width) { return plan }
        }
        return nil
    }

    /// Assign levels using the longest path from a root. DFS finishing order
    /// lets a cycle close with a backwards arrow without changing its endpoints.
    private func layers() -> [[Slot]] {
        var children = [[Int]](repeating: [], count: nodes.count)
        for edge in edges {
            children[edge.source].append(edge.target)
        }
        var visited = Set<Int>()
        var order: [Int] = []
        func visit(_ node: Int) {
            guard visited.insert(node).inserted else { return }
            for child in children[node] {
                visit(child)
            }
            order.append(node)
        }
        for node in nodes.indices {
            visit(node)
        }
        var ranks = [Int](repeating: 0, count: nodes.count)
        var positions = ranks
        for (index, node) in order.reversed().enumerated() {
            positions[node] = index
        }
        for node in order.reversed() {
            for child in children[node] where positions[node] < positions[child] {
                ranks[child] = max(ranks[child], ranks[node] + 1)
            }
        }
        var layers = [[Slot]](repeating: [], count: (ranks.max() ?? 0) + 1)
        var slots = ranks
        for node in nodes.indices {
            slots[node] = layers[ranks[node]].count
            layers[ranks[node]].append(Slot(node: node))
        }
        // Reserve a clear lane through each intermediate level of a long link.
        for (index, edge) in edges.enumerated() {
            let forward = ranks[edge.source] < ranks[edge.target]
            let first = forward ? edge.source : edge.target
            let last = forward ? edge.target : edge.source
            layers[ranks[first]][slots[first]].outputs.append(index)
            for rank in (ranks[first] + 1) ..< ranks[last] {
                layers[rank].append(Slot(node: nil, inputs: [index], outputs: [index]))
            }
            layers[ranks[last]][slots[last]].inputs.append(index)
        }
        // Keep long links near their sources as they pass through a level.
        // Order attachment points by the position of the opposite endpoint.
        var origins = [Int](repeating: 0, count: edges.count)
        for index in 1 ..< layers.count {
            for (position, slot) in layers[index - 1].enumerated() {
                for edge in slot.outputs {
                    origins[edge] = position
                }
            }
            for slotIndex in layers[index].indices {
                layers[index][slotIndex].inputs.sort { origins[$0] < origins[$1] }
            }
            /// Every slot beyond the first level has at least one incoming
            /// segment. Break ties by the declaration order of the destination.
            func position(_ slot: Slot) -> (Int, Int) {
                let edge = slot.inputs[0]
                return (origins[edge], slot.node ?? edges[edge].target)
            }
            layers[index].sort { position($0) < position($1) }
            let targets = layers[index].flatMap(\.inputs)
            let targetOrder = Dictionary(uniqueKeysWithValues: zip(targets, targets.indices))
            for slotIndex in layers[index - 1].indices {
                layers[index - 1][slotIndex].outputs.sort { targetOrder[$0, default: 0] < targetOrder[$1, default: 0] }
            }
        }
        return layers
    }
}

private struct Slot {
    let node: Int?
    var inputs: [Int] = []
    var outputs: [Int] = []
}

/// Depth follows the direction of the graph. Breadth runs along a level.
/// In LR these are columns and rows, and in TD they are rows and columns.
private struct FlowLayout {
    let horizontal: Bool
    let compact: Bool
    let labels: [WrappedText]
    let captions: [WrappedText?]

    private func depth(_ label: WrappedText) -> Int {
        horizontal ? label.width : label.lines.count
    }

    private func breadth(_ label: WrappedText) -> Int {
        horizontal ? label.lines.count : label.width
    }

    private struct Level {
        var start = 0
        var breadth = 0
        var depth = 0
        var boxes: [(node: Int, start: Int, breadth: Int)] = []
        var inputs: [Int: Int] = [:]
        var outputs: [Int: Int] = [:]
        var through: Set<Int> = []
    }

    private func level(_ slots: [Slot]) -> Level {
        var result = Level()
        let padding = compact ? 2 : 4
        for slot in slots {
            if result.breadth > 0 { result.breadth += compact ? 1 : 3 }
            let start = result.breadth
            guard let node = slot.node else {
                let edge = slot.inputs[0]
                result.through.insert(edge)
                result.inputs[edge] = start
                result.outputs[edge] = start
                result.breadth += 1
                continue
            }
            // Each link has its own attachment point. Captions sit on the final
            // segment, so adjacent inputs need enough room for both labels.
            let sizes = slot.inputs.map { captions[$0].map(breadth) ?? 1 }
            let inputSpan = max(0, sizes.reduce(0, +) + sizes.count - 1)
            let outputSpan = max(0, 2 * slot.outputs.count - 1)
            let box = max(breadth(labels[node]) + (horizontal ? 2 : padding), max(inputSpan, outputSpan) + 2)
            result.boxes.append((node, start, box))
            result.breadth += box
            result.depth = max(result.depth, depth(labels[node]) + (horizontal ? padding : 2))
            var position = start + box / 2 - inputSpan / 2
            for (index, edge) in slot.inputs.enumerated() {
                result.inputs[edge] = position + sizes[index] / 2
                position += sizes[index] + 1
            }
            for (index, edge) in slot.outputs.enumerated() {
                result.outputs[edge] = start + box / 2 - outputSpan / 2 + index * 2
            }
        }
        return result
    }

    private struct Link {
        let edge: Int
        let source: Int
        let target: Int
        let atStart: Bool
        let atEnd: Bool
        var turn = 0

        var span: ClosedRange<Int> {
            min(source, target) ... max(source, target)
        }
    }

    private struct Gap {
        var links: [Link] = []
        var turns = 0
        var labelDepth = 0
        var depth: Int {
            2 + turns + labelDepth
        }
    }

    private func gap(_ first: Level, _ second: Level) -> Gap? {
        var gap = Gap()
        var pending: [Link] = []
        for edge in first.outputs.keys.sorted() {
            guard let source = first.outputs[edge], let target = second.inputs[edge] else { return nil }
            let link = Link(edge: edge, source: source, target: target, atStart: !first.through.contains(edge), atEnd: !second.through.contains(edge))
            if link.atEnd, let label = captions[edge] { gap.labelDepth = max(gap.labelDepth, depth(label)) }
            if source == target {
                gap.links.append(link)
            } else {
                pending.append(link)
            }
        }
        // Bend the outermost strokes first when a set of links fans out.
        pending.sort { lhs, rhs in
            let left = lhs.source > lhs.target
            if left != (rhs.source > rhs.target) { return left }
            return left ? lhs.source < rhs.source : lhs.source > rhs.source
        }
        // When an input lines up with a different output, route the output
        // first. A bend must follow all overlapping bends to preserve that order.
        var tracks: [[ClosedRange<Int>]] = []
        while !pending.isEmpty {
            guard let next = pending.firstIndex(where: { link in !pending.contains { $0.source == link.target } }) else { return nil }
            var link = pending.remove(at: next)
            let track = tracks.lastIndex { spans in
                spans.contains { $0.overlaps(link.span) }
            }.map { $0 + 1 } ?? 0
            if track == tracks.count { tracks.append([]) }
            tracks[track].append(link.span)
            link.turn = track
            gap.links.append(link)
        }
        gap.turns = tracks.count
        return gap
    }

    func plan(_ layers: [[Slot]], chart: Flowchart, width: Int) -> DiagramPlan? {
        var levels = layers.map(level)
        let widest = levels.map(\.breadth).max() ?? 0
        guard widest <= (horizontal ? 4096 : width) else { return nil }
        var gaps: [Gap] = []
        var length = 0
        for index in levels.indices {
            let offset = widest / 2 - levels[index].breadth / 2
            levels[index].inputs = levels[index].inputs.mapValues { $0 + offset }
            levels[index].outputs = levels[index].outputs.mapValues { $0 + offset }
            if index > 0 {
                guard let space = gap(levels[index - 1], levels[index]) else { return nil }
                gaps.append(space)
                length += space.depth
            }
            levels[index].start = length
            length += levels[index].depth
            guard length <= (horizontal ? width : 4096) else { return nil }
        }
        guard var plan = DiagramPlan(width: horizontal ? length : widest, height: horizontal ? widest : length) else { return nil }
        for level in levels {
            for box in level.boxes {
                let cross = widest / 2 - level.breadth / 2 + box.start
                plan.box(labels[box.node], shape: chart.nodes[box.node].shape, colors: chart.nodes[box.node].colors,
                         column: horizontal ? level.start : cross, row: horizontal ? cross : level.start,
                         width: horizontal ? level.depth : box.breadth, height: horizontal ? box.breadth : level.depth)
            }
            for edge in level.through {
                if let position = level.inputs[edge] {
                    let line = chart.edges[edge].line(horizontal: horizontal)
                    for along in level.start ..< level.start + level.depth {
                        stroke(line, along, position, edge: chart.edges[edge], in: &plan)
                    }
                }
            }
        }
        for (index, gap) in gaps.enumerated() {
            draw(gap, after: levels[index], before: levels[index + 1], chart: chart, in: &plan)
        }
        return plan
    }

    private func stroke(_ glyph: String, _ along: Int, _ across: Int, edge: Flowchart.Edge, in plan: inout DiagramPlan) {
        plan.write(glyph, at: horizontal ? along : across, horizontal ? across : along, role: .accent, colors: .init(foreground: edge.colors.stroke))
    }

    private func draw(_ gap: Gap, after level: Level, before next: Level, chart: Flowchart, in plan: inout DiagramPlan) {
        let start = level.start + level.depth
        let end = start + gap.depth - 1
        var stems = [Set<Int>](repeating: [], count: gap.turns)
        for link in gap.links {
            let edge = chart.edges[link.edge]
            let line = edge.line(horizontal: horizontal)
            let turn = start + 1 + link.turn
            for along in start ... end {
                if along == turn && link.source != link.target { continue }
                let across = along < turn ? link.source : link.target
                stroke(line, along, across, edge: edge, in: &plan)
                if along > start, along <= start + gap.turns { stems[along - start - 1].insert(across) }
            }
        }
        for link in gap.links {
            let edge = chart.edges[link.edge]
            let turn = start + 1 + link.turn
            if link.source != link.target {
                let increasing = link.source < link.target
                stroke(increasing ? (horizontal ? "╮" : "╰") : "╯", turn, link.source, edge: edge, in: &plan)
                stroke(increasing ? (horizontal ? "╰" : "╮") : "╭", turn, link.target, edge: edge, in: &plan)
                let line = edge.line(horizontal: !horizontal)
                for across in (link.span.lowerBound + 1) ..< link.span.upperBound {
                    stroke(stems[link.turn].contains(across) ? "┼" : line, turn, across, edge: edge, in: &plan)
                }
            }
            let reversed = level.boxes.contains { $0.node == edge.target } || next.boxes.contains { $0.node == edge.source }
            if link.atStart {
                if reversed, edge.directed {
                    stroke(horizontal ? "◀" : "▲", start, link.source, edge: edge, in: &plan)
                } else {
                    stroke(horizontal ? "├" : "┬", start - 1, link.source, edge: edge, in: &plan)
                }
            }
            if link.atEnd {
                if edge.directed, !reversed {
                    stroke(horizontal ? "▶" : "▼", end, link.target, edge: edge, in: &plan)
                } else {
                    stroke(horizontal ? "┤" : "┴", end + 1, link.target, edge: edge, in: &plan)
                }
                if let label = captions[link.edge] {
                    for (offset, text) in label.lines.enumerated() {
                        let column = horizontal ? end - label.width : link.target - CellWidth.length(of: text) / 2
                        let row = horizontal ? link.target - label.lines.count / 2 : end - label.lines.count
                        plan.write(text, at: column, row + offset, role: .secondary, colors: .init(foreground: edge.colors.text))
                    }
                }
            }
        }
    }
}
