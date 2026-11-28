import TerminalUI
import TerminalUIBridge

@MainActor
func checkScopedEditor() {
    for builtIn in [true, false] {
        var submissions = 0
        let editor = editorElement(builtIn: builtIn, value: "Draft", multiline: true)
        let app = ApplicationHarness(root: EngineContent(editor).onSubmit { submissions += 1 })
        precondition(app.preview(width: 20, height: 2)[0].hasPrefix("Draft"))
        app.send(KeyEvent.enter)
        precondition(submissions == 1)
    }
}
