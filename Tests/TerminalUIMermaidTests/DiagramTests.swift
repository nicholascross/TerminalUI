import TerminalUI
import TerminalUIEngine
import TerminalUIMermaid
import Testing

private let architecture = """
flowchart TD
    Typed["Declarative API<br/>TerminalUI"] --> Components["Component runtime"]
    Raw["Raw API<br/>TerminalUIEngine"] --> Elements["Resolved Element tree"]
    Components --> Elements
    Elements --> Engine["Shared layout, rendering, and interaction"]
    Engine -->|Cell grid| Host["Terminal host"]
    Host -->|Terminal output| TTY["Controlling terminal"]
    Bridge["TerminalUIBridge"] --- Typed
    Bridge --- Raw
"""

private let workflow = """
flowchart LR
    A(Edit) --> B{Valid?}
    B -->|Yes| C[Save]
    B -->|No| D[Error]
"""

private let sequence = """
sequenceDiagram
    participant C as Client
    participant S as Server
    C->>S: GET /items
    S-->>C: 200 OK
"""

@MainActor
struct DiagramTests {
    @Test func `architecture has all labels and only six arrows`() throws {
        let diagram = try Element.mermaidDiagram(MermaidDocument(architecture))
        let engine = UIEngine()
        for width in [80, 40] {
            let lines = engine.render(diagram, width: width, height: 50)
            let text = lines.joined()
            #expect(!text.contains("<br"))
            #expect(!text.contains("flowchart"))
            #expect(!text.contains("┼"))
            #expect(text.count(where: { $0 == "▼" }) == 6)
            for label in ["TerminalUIBridge", "Raw API", "TerminalUIEngine", "Declarative API", "Component runtime",
                          "Resolved Element tree", "interaction", "Cell grid", "Terminal host", "Terminal output", "Controlling terminal"]
            {
                #expect(text.contains(label))
            }
        }
    }

    @Test func `typed and raw views match with source or document`() throws {
        let doc = try MermaidDocument(workflow)
        let raw = UIEngine().render(.mermaidDiagram(workflow), width: 48, height: 12)
        #expect(raw == UIEngine().render(.mermaidDiagram(doc), width: 48, height: 12))
        for view in [MermaidDiagram(workflow), MermaidDiagram(doc)] {
            #expect(TerminalApp(root: view).preview(width: 48, height: 12) == raw)
        }
        let output = raw.joined()
        #expect(output.contains("╭──────╮"))
        #expect(output.contains("╭────────╮"))
        #expect(output.contains("╰────────╯"))
        #expect(output.contains("├─╯"))
        #expect(output.contains("├─╮"))
        #expect(output.contains("Yes▶│ Save"))
        #expect(output.contains("No▶│ Error"))
        #expect(output.count(where: { $0 == "▶" }) == 3)
    }

    @Test func `mixed solid and dotted dependencies retain all arrows on resize`() throws {
        let source = """
        flowchart TD
            Praxis --> TerminalUI
            Praxis --> ModelCommunication
            Praxis --> Experience
            Experience --> CPraxisSQLite
            CPraxisSQLite --> SQLite
            Praxis -.-> Agency
            Praxis -.-> Education
            Praxis -.-> Assessment
            Education -.-> Communication
            Assessment -.-> Communication
            Agency -.-> Communication
            Agency -.-> Experience
            Agency -.-> WorkingMemory
            WorkingMemory -.-> Experience
            WorkingMemory -.-> Communication
            Experience -.-> Communication
        """
        let diagram = try Element.mermaidDiagram(MermaidDocument(source))
        let engine = UIEngine()
        for width in [120, 80, 60, 40, 80] {
            let lines = engine.render(diagram, width: width, height: 60)
            let output = lines.joined()
            #expect(output.count(where: { $0 == "▼" }) == 16)
            #expect(output.contains("╌"))
            #expect(output.contains("┊"))
            if width >= 80 {
                #expect(lines[3].contains("│ │ │ ┊ ┊ ┊"))
                #expect(output.contains("ModelCommunication"))
                #expect(output.contains("WorkingMemory"))
                #expect(output.contains("CPraxisSQLite"))
                #expect(output.count(where: { $0 == "┼" }) <= 1)
            }
        }
    }

    @Test func `dotted links accept compact syntax labels and optional arrowheads`() throws {
        let source = "graph LR; one-two-.->|ready|B-.-C -. next .-> D"
        let diagram = try Element.mermaidDiagram(MermaidDocument(source))
        let lines = UIEngine().render(diagram, width: 60, height: 3)
        #expect(lines[1].contains("one-two ├╌ready▶│ B ├╌╌┤ C ├╌next▶│ D"))
        #expect(throws: MermaidDocument.ParseError.self) { try MermaidDocument("flowchart TD; A -.->") }
    }

    @Test func `merge and return links keep their own direction`() throws {
        for direction in ["LR", "TD"] {
            let source = "graph \(direction); A-->B-->C; C-- retry -->A; A-->D; D-->C"
            let output = try UIEngine().render(.mermaidDiagram(MermaidDocument(source)), width: 64, height: 30).joined()
            #expect(output.contains("retry"))
            #expect(output.count(where: { $0 == (direction == "LR" ? "▶" : "▼") }) == 4)
            #expect(output.count(where: { $0 == (direction == "LR" ? "◀" : "▲") }) == 1)
        }
    }

    @Test func `quoted labels comments and references`() throws {
        let source = """
        %% header
        graph TB; A["x; %% --> y<br/>z"] --- B %% comment
        B[Last]
        """
        let frame = try UIEngine().render(.mermaidDiagram(MermaidDocument(source)), width: 32, height: 12)
        #expect(frame[1].contains("x; %% --> y"))
        #expect(frame[2].contains("z"))
        #expect(frame.joined().contains("Last"))
        #expect(!frame.joined().contains("▼"))
        #expect(!frame.joined().contains("comment"))
    }

    @Test func `flowchart colours override only the specified theme properties`() throws {
        let source = """
        graph LR
            A:::status -->|go| B
            class B status
            classDef status fill:#123,stroke:#abc,color:white
            style B color:red
            linkStyle 0 stroke:#abcdef,color:#fed
        """
        let tree = try Element.mermaidDiagram(MermaidDocument(source))
        let grid = UIEngine().renderGrid(tree, width: 14, height: 3)
        #expect(grid.lines[1] == "│ A ├─go▶│ B │")
        #expect(grid[0, 0]?.style.foreground == .rgb(170, 187, 204))
        for column in [1, 2, 3, 10, 11, 12] {
            #expect(grid[column, 1]?.style.background == .rgb(17, 34, 51))
        }
        #expect(grid[2, 1]?.style.foreground == .rgb(255, 255, 255))
        #expect(grid[11, 1]?.style.foreground == .rgb(255, 0, 0))
        for column in [4, 5, 8] {
            #expect(grid[column, 1]?.style.foreground == .rgb(171, 205, 239))
        }
        #expect(grid[6, 1]?.style.foreground == .rgb(255, 238, 221))
    }

    @Test func `partial styles preserve theme changes and wrapped fills`() throws {
        let tree = try Element.mermaidDiagram(MermaidDocument("graph TD; A[界<br/>x]; classDef default fill:#123456"))
        let engine = UIEngine()
        for color in [TextStyle.Color.red, .blue] {
            engine.theme.heading.foreground = color
            let grid = engine.renderGrid(tree, width: 6, height: 4)
            for row in 1 ... 2 {
                #expect(grid[2, row]?.style.foreground == color)
                #expect(grid[2, row]?.style.background == .rgb(18, 52, 86))
            }
        }
    }

    @Test func `wide labels and theme changes`() {
        let tree = Element.mermaidDiagram("flowchart LR\nA[界面] --> B[API]")
        var theme = Theme()
        theme.heading.foreground = .red
        theme.border.foreground = .green
        theme.accent.foreground = .yellow
        let engine = UIEngine(theme: theme)
        let grid = engine.renderGrid(tree, width: 17, height: 3)
        #expect(grid.lines == ["┌──────┐  ┌─────┐", "│ 界面 ├─▶│ API │", "└──────┘  └─────┘"])
        #expect(grid[2, 1]?.style.foreground == .red)
        #expect(grid[7, 0]?.style.foreground == .green)
        #expect(grid[9, 1]?.style.foreground == .yellow)
        engine.theme.accent.foreground = .magenta
        #expect(engine.renderGrid(tree, width: 17, height: 3)[9, 1]?.style.foreground == .magenta)
    }

    @Test func `responsive source fallback uses content width and restores diagram`() {
        let tree = Element.panel(title: "Test", content: .scrollView(id: "chart", content: .mermaidDiagram(sequence), showsScrollbar: true))
        let engine = UIEngine()
        let original = engine.render(tree, width: 36, height: 10)
        #expect(original[2].contains("Client"))
        #expect(engine.render(tree, width: 23, height: 10)[2].contains("│Client│"))
        let narrow = engine.render(tree, width: 9, height: 10)
        #expect(narrow[1].contains("sequen"))
        #expect(engine.render(tree, width: 36, height: 10) == original)
    }

    @Test func `sequence lifelines and messages`() throws {
        let tree = try Element.mermaidDiagram(MermaidDocument(sequence))
        let lines = UIEngine().render(tree, width: 24, height: 7)
        #expect(lines == [
            "┌────────┐    ┌────────┐",
            "│ Client │    │ Server │",
            "└────┬───┘    └────┬───┘",
            "     │ GET /items  │    ",
            "     ├────────────▶│    ",
            "     │   200 OK    │    ",
            "     │◀╌╌╌╌╌╌╌╌╌╌╌╌┤    ",
        ])
    }

    @Test func `nested optional messages and alternatives share lifelines`() throws {
        let source = """
        sequenceDiagram
            autonumber
            alt hit
                opt log
                    A->>B: Go
                end
            else miss
                B-->>A: No
            else
                A->>B: OK
            end
            B-->>A: Bye
        """
        let document = try MermaidDocument(source)
        let frame = UIEngine().render(.mermaidDiagram(document), width: 22, height: 17)
        #expect(frame == [
            "    ┌───┐    ┌───┐    ",
            "    │ A │    │ B │    ",
            "    └─┬─┘    └─┬─┘    ",
            "┌ alt [hit] ─────────┐",
            "│ ┌ opt [log] ─────┐ │",
            "│ │   │ 1. Go  │   │ │",
            "│ │   ├───────▶│   │ │",
            "│ └────────────────┘ │",
            "├ else [miss] ───────┤",
            "│     │ 2. No  │     │",
            "│     │◀╌╌╌╌╌╌╌┤     │",
            "├ else ──────────────┤",
            "│     │ 3. OK  │     │",
            "│     ├───────▶│     │",
            "└────────────────────┘",
            "      │ 4. Bye │      ",
            "      │◀╌╌╌╌╌╌╌┤      ",
        ])
    }

    @Test func `wrapped loop conditions keep self messages inside the frame`() {
        let source = "sequenceDiagram; loop retry<br/>界面; A->>A: Go; end"
        let frame = TerminalApp(root: MermaidDiagram(source)).preview(width: 16, height: 10)
        #expect(frame[3].contains("loop [retry"))
        #expect(frame[4].contains("界面]"))
        #expect(frame[6].contains("├──┐"))
        #expect(frame[8].contains("◀─┘"))
        #expect(frame[9].hasPrefix("└"))
    }

    @Test func `self message and numbering across participants`() throws {
        let input = """
        sequenceDiagram
            autonumber
            actor A as User
            A->>B: Fetch: 界面
            B->>B: Check cache
            B->>C: Query
            C-->>A: Done
        """
        let output = try UIEngine().render(.mermaidDiagram(MermaidDocument(input)), width: 60, height: 20).joined()
        for token in ["User", "1. Fetch: 界面", "2. Check cache", "├──┐", "◀─┘", "3. Query", "4. Done", "◀╌╌"] {
            #expect(output.contains(token))
        }
    }

    @Test func `scrolling reaches the final diagram row`() {
        let engine = UIEngine()
        let tree = Element.scrollView(id: "view", content: .mermaidDiagram(architecture))
        #expect(engine.render(tree, width: 60, height: 6).joined().contains("TerminalUIBridge"))
        _ = engine.handle(.end, in: tree)
        #expect(engine.render(tree, width: 60, height: 6).joined().contains("Controlling terminal"))
    }

    @Test func `unsupported input falls back as a whole`() {
        for source in ["graph TD\nA -->", "pie\nA", "sequenceDiagram\nA->>B: Hi\nopt Ready\nelse Invalid\nend",
                       "flowchart LR\nA[Unclosed", "graph TD\nA --> A", "graph LR\nA --> B\nstyle B fill:#xyz"]
        {
            #expect(throws: MermaidDocument.ParseError.self) { try MermaidDocument(source) }
            let engine = UIEngine()
            let rendered = engine.render(.mermaidDiagram(source), width: 30, height: 8)
            #expect(rendered == engine.render(.paragraph(source), width: 30, height: 8))
        }
    }

    @Test func `multiline link labels leave room for both endpoints`() throws {
        for direction in ["LR", "TD"] {
            let document = try MermaidDocument("graph \(direction); A -->|first<br>second| B")
            let frame = UIEngine().render(.mermaidDiagram(document), width: 48, height: 14)
            let first = try #require(frame.firstIndex { $0.contains("first") })
            #expect(frame[first + 1].contains("second"))
            #expect(frame.joined().contains(direction == "LR" ? "▶" : "▼"))
        }
    }

    @Test func `sequence messages can cross a lifeline without gaining arrowheads`() throws {
        let source = """
        sequenceDiagram
            participant A
            participant B
            participant C
            A->C: First
            C-->A: Second
        """
        let frame = try UIEngine().render(.mermaidDiagram(MermaidDocument(source)), width: 40, height: 7)
        #expect(frame[4].contains("├───"))
        #expect(frame[6].contains("╌╌╌┤"))
        #expect(!frame.joined().contains("▶"))
        #expect(!frame.joined().contains("◀"))
    }

    @Test func `narrow and empty allocations`() {
        let engine = UIEngine()
        for source in [
            architecture,
            sequence,
            workflow,
            "sequenceDiagram;opt 界面;loop retry;A->>B: Go;end;end",
            "sequenceDiagram\nA->>A: retry",
            "graph TD\nA[界面]-->B",
        ] {
            let tree = Element.mermaidDiagram(source)
            for width in 0 ... 36 {
                let lines = engine.render(tree, width: width, height: 8)
                #expect(lines.allSatisfy { CellWidth.length(of: $0) == width })
            }
        }
    }
}

struct ParserTests {
    @Test func `fragment keywords can still send messages`() throws {
        _ = try MermaidDocument("sequenceDiagram; opt ->> alt: Go; alt -->> end: Done; end -> opt: Next")
    }

    @Test func `fragment diagnostics identify the offending line or unclosed block`() {
        for (body, line) in [("end", 3), ("else nope", 3), ("loop retry\nelse nope\nend", 4),
                             ("alt hit\nopt log\nend", 3), ("opt ready\nend extra", 4)]
        {
            do {
                _ = try MermaidDocument("sequenceDiagram\nA->>B: Hi\n" + body)
                Issue.record("Accepted invalid fragment")
            } catch {
                #expect(error.line == line)
            }
        }
    }

    @Test func `line numbers include comments and blank lines`() {
        do {
            _ = try MermaidDocument("%% title\r\nflowchart TD\r\n\r\nA --> B\r\nB -->")
            Issue.record("Accepted an incomplete link")
        } catch {
            #expect(error.line == 5)
            #expect(error.description.contains("identifier"))
        }
    }

    @Test func `style keywords can still name nodes`() throws {
        _ = try MermaidDocument("graph LR; class --> linkStyle; linkStyle [Link] --> B")
    }

    @Test func `invalid styles report the declaration line`() {
        for statement in ["style A fill:#1234", "style A stroke:#fff,", "style A opacity:0", "style X color:red",
                          "class A missing", "linkStyle 1 stroke:red", "linkStyle 0 fill:#123"]
        {
            do {
                _ = try MermaidDocument("graph LR\nA-->B\n" + statement)
                Issue.record("Accepted invalid style")
            } catch {
                #expect(error.line == 3)
            }
        }
    }

    @Test func `rejects oversized or unsafe input`() {
        for input in ["", "graph TD", "graph TD\nA[\u{1B}[31m]", "graph TD\nA[\(String(repeating: "x", count: 2049))]",
                      String(repeating: "x", count: 65537), "graph LR\n" + (0 ... 128).map { "A\($0)" }.joined(separator: "-->"),
                      "sequenceDiagram\n" + String(repeating: "A->>B: Hi\n", count: 257)]
        {
            #expect(throws: MermaidDocument.ParseError.self) { try MermaidDocument(input) }
        }
    }
}
