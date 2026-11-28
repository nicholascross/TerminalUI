import TerminalUIEngine

/// SwiftPM compiles the production editor sources as part of this independent package.
@main
struct IndependentEditorConsumer {
    static func main() async throws {
        if CommandLine.arguments.contains("--terminal") {
            try await runTerminal(builtIn: CommandLine.arguments.contains("--built-in"))
            return
        }
        editing()
        viewport()
        stateIdentity()
        largeValue()
        await checkScopedEditor()
    }

    private static func editing() {
        let editor = Comparison(multiline: true, value: "", width: 12, height: 3)
        precondition(editor.render().lines[0].hasPrefix("Draft"))
        editor.key(.paste("abc\r\ndef\r界\u{7}"), text: "abc\ndef\n界")
        editor.key(.up)
        editor.key(.shiftUp)
        editor.key(.character("X"), text: "abXf\n界")
        editor.key(.home)
        editor.key(.shiftRight)
        editor.key(.delete, text: "bXf\n界")
        editor.key(.end)
        editor.key(.enter, text: "bXf\n\n界")
        editor.key(.backspace, text: "bXf\n界")
        editor.submit = true
        editor.key(.enter, action: .activated("save"))
        editor.key(.shiftEnter, text: "bXf\n\n界")
        editor.key(.altCharacter("x"), action: .unhandledKey(.altCharacter("x")))
        editor.enabled = false
        _ = editor.render()
        precondition(editor.focusedID == nil)
        editor.key(.enter, action: .unhandledKey(.enter))
        editor.enabled = true
        _ = editor.render()
        precondition(editor.focusedID == "editor")

        let field = Comparison(multiline: false, value: "", width: 5, height: 1)
        field.key(.paste("界abc\r\ndef\u{1B}"), text: "界abc def")
        field.key(.enter, action: .unhandledKey(.enter))
        field.key(.home)
        precondition(field.render().lines[0].hasPrefix("界abc"))
        field.key(.end)
        precondition(field.render().lines[0].contains("def"))
        field.key(.shiftLeft)
        field.key(.paste("!"), text: "界abc de!")
    }

    private static func viewport() {
        let editor = Comparison(multiline: true, value: "aa\nbb\ncc\ndd\nee\nff\ngg\nhh", width: 10, height: 2)
        let initial = editor.render()
        precondition(initial.lines[0].hasPrefix("gg"))
        editor.mouse(.init(.scrollUp, column: 0, row: 0), result: .repaint)
        precondition(editor.render().lines[0].hasPrefix("dd"))
        editor.mouse(.init(.press, column: 0, row: 0), result: .rebuild(action: nil))
        editor.key(.character("!"), text: "aa\nbb\ncc\n!dd\nee\nff\ngg\nhh")
        editor.width = 3
        editor.theme = .light
        precondition(editor.render().width == 3)
        editor.width = 8
        editor.render()
        editor.key(.end)
        editor.key(.down)
        editor.key(.character("?"), text: "aa\nbb\ncc\n!dd\nee?\nff\ngg\nhh")
    }

    private static func stateIdentity() {
        let editor = Comparison(multiline: true, value: "abcd", width: 8, height: 2)
        _ = editor.render()
        editor.key(.left)
        editor.reset()
        editor.key(.character("!"), text: "abcd!")
        editor.key(.home)
        editor.multiline = false
        _ = editor.render()
        editor.key(.character("?"), text: "abcd!?")
    }

    private static func largeValue() {
        let value = String(repeating: "a", count: 100_012) + "界"
        let editor = Comparison(multiline: true, value: value, width: 14, height: 2)
        _ = editor.render()
        editor.key(.backspace, text: String(value.dropLast()))
        editor.key(.paste("z"), text: String(value.dropLast()) + "z")
    }

    @MainActor
    private static func runTerminal(builtIn: Bool) async throws {
        let host = TerminalHost(configuration: .init(colorCapability: .none, mouseEnabled: true))
        let application = EditorApplication(host: host, builtIn: builtIn)
        try await host.run(application)
        let value = application.value.split(separator: "\n", omittingEmptySubsequences: false).joined(separator: "|")
        print("Editor final value: \(value)")
        print("Editor view calls: \(application.viewCalls)")
    }
}

func editorElement(builtIn: Bool, value: String, multiline: Bool) -> Element {
    if builtIn {
        return multiline ? .textEditor(id: "editor", value: value, placeholder: "Draft")
            : .textField(id: "editor", value: value, placeholder: "Draft")
    }
    return .retainedSurface(EditorSurface(value: value, placeholder: "Draft", multiline: multiline),
                            id: "editor", focusable: true, scrollable: multiline, stateVariant: multiline)
}

private final class Comparison {
    private let engines = [UIEngine(), UIEngine()]
    var value: String
    var multiline: Bool
    var width: Int
    let height: Int
    var submit = false
    var enabled = true
    var theme = Theme.terminalNative {
        didSet { for engine in engines { engine.theme = theme } }
    }
    var focusedID: String? { engines[0].focusedID }

    init(multiline: Bool, value: String, width: Int, height: Int) {
        self.multiline = multiline
        self.value = value
        self.width = width
        self.height = height
    }

    private func root(builtIn: Bool) -> Element {
        let editor = editorElement(builtIn: builtIn, value: value, multiline: multiline)
            .enabled(enabled).role(.accent).style(.init(background: .default))
        return submit ? editor.onSubmit("save") : editor
    }

    @discardableResult
    func render() -> CellGrid {
        let frame = engines[0].renderGrid(root(builtIn: true), width: width, height: height)
        precondition(frame == engines[1].renderGrid(root(builtIn: false), width: width, height: height))
        precondition(engines[0].focusedID == engines[1].focusedID)
        precondition(engines[0].metrics == engines[1].metrics)
        return frame
    }

    func key(_ key: KeyEvent, text: String? = nil, action: UIAction? = nil) {
        let expected = text.map { UIAction.textChanged("editor", $0) } ?? action
        let builtIn = engines[0].handleEvent(key, in: root(builtIn: true))
        let independent = engines[1].handleEvent(key, in: root(builtIn: false))
        precondition(builtIn == independent && independent.action == expected, "Unexpected result for \(key)")
        if let text { value = text }
        render()
    }

    func mouse(_ mouse: MouseEvent, result: UIEventResult) {
        for engine in engines { precondition(engine.handleMouseEvent(mouse) == result) }
    }

    func reset() {
        for engine in engines { engine.resetState(for: "editor") }
        render()
    }
}

@MainActor
private final class EditorApplication: TerminalApplication {
    let host: TerminalHost
    let builtIn: Bool
    var value = "aa\nbb\ncc\ndd\nee\nff\ngg\nhh"
    var viewCalls = 0

    init(host: TerminalHost, builtIn: Bool) {
        self.host = host
        self.builtIn = builtIn
    }

    func view() -> Element {
        viewCalls += 1
        return editorElement(builtIn: builtIn, value: value, multiline: true)
    }

    func handle(_ action: UIAction) {
        switch action {
        case let .textChanged("editor", text): value = text
        case .unhandledKey(.controlC): host.stop()
        default: break
        }
    }
}
