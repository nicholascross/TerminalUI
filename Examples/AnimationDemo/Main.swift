import TerminalUI

@main
@TerminalApplication
struct AnimationDemo {
    var root: some TerminalView {
        AnimationScreen()
    }
}

@TerminalComponent
private struct AnimationScreen: TerminalView {
    @ApplicationContext private var application
    @State private var running = true
    @State private var independent = false
    @State private var load = 1
    @State private var fullscreen = false

    private static let rowCounts = [1, 4, 10, 20]
    private static let interval = Duration.milliseconds(33)

    var body: some TerminalView {
        let size = fullscreen ? application.terminalSize : nil
        let rows = size.map { max(0, $0.rows - 1) } ?? Self.rowCounts[load]
        let columns = size?.columns ?? 24
        let tiles = rows * columns
        let timelines = running && tiles > 0 ? (independent ? tiles : 1) : 0
        let grid = animation(rows: rows, columns: columns, spacing: fullscreen ? 0 : 1)

        Column(spacing: fullscreen ? 0 : 1) {
            if !fullscreen {
                Text("Animation stress test").role(.heading).height(.fixed(1))
                Text("Tiles \(tiles)  ·  Active timelines \(timelines)  ·  Interval 33 ms").role(.secondary)
                    .height(.fixed(1))
            }
            Row(spacing: 2) {
                InputCounter()
                Button(fullscreen ? "Restore" : "Fullscreen", id: "fullscreen")
                    .onActivate { fullscreen.toggle() }
                    .keyboardShortcut(.altCharacter("f"))
                Button(running ? "Stop" : "Start", id: "run")
                    .onActivate { running.toggle() }
                    .keyboardShortcut(.altCharacter("r"))
                Button(independent ? "Per tile" : "Shared", id: "mode")
                    .onActivate { independent.toggle() }
                    .keyboardShortcut(.altCharacter("s"))
                if fullscreen {
                    Text("\(tiles) tiles").role(.secondary)
                } else {
                    Button("Load", id: "load")
                        .onActivate { load = (load + 1) % Self.rowCounts.count }
                        .keyboardShortcut(.altCharacter("l"))
                }
            }
            .height(.fixed(1))
            if fullscreen {
                grid
            } else {
                Panel("Tile grid") { grid }
                    .height(.fit(maximum: rows + 2))
                Text("Alt+F Fullscreen  ·  Alt+R Start/Stop  ·  Alt+S Mode  ·  Alt+L Load  ·  Ctrl-C Quit").role(.muted)
                    .height(.fixed(1))
            }
        }
        .onAction { action in
            switch action {
            case .unhandledKey(.controlC): application.stop()
            case .unhandledKey(.escape) where fullscreen: fullscreen = false
            default: return false
            }
            return true
        }
    }

    @ViewBuilder
    private func animation(rows: Int, columns: Int, spacing: Int) -> some TerminalView {
        if !running {
            Text("Stopped").role(.secondary)
        } else if rows > 0, columns > 0 {
            if independent {
                TileGrid(rows: rows, columns: columns, spacing: spacing, interval: Self.interval)
            } else {
                TimelineView(every: Self.interval) { sample in
                    TileGrid(rows: rows, columns: columns, spacing: spacing, interval: Self.interval, sharedStep: sample.step)
                }
            }
        }
    }
}

@TerminalComponent
private struct InputCounter: TerminalView {
    @State private var count = 0

    var body: some TerminalView {
        Button("Count \(count)", id: "count").onActivate { count += 1 }
    }
}

private struct TileGrid: TerminalView {
    private static let glyphs = ["░", "▒", "▓", "█", "▓", "▒"]

    let rows: Int
    let columns: Int
    let spacing: Int
    let interval: Duration
    var sharedStep: Int?

    var body: some TerminalView {
        Column {
            for row in 0 ..< rows {
                Row(spacing: spacing) {
                    for column in 0 ..< columns {
                        let phase = row + column
                        if let sharedStep {
                            tile(step: sharedStep, phase: phase)
                        } else {
                            TimelineView(every: interval) { sample in
                                tile(step: sample.step, phase: phase)
                            }
                        }
                    }
                }
            }
        }
    }

    private func tile(step: Int, phase: Int) -> Text {
        let index = (step % Self.glyphs.count + phase) % Self.glyphs.count
        return Text(Self.glyphs[index])
    }
}
