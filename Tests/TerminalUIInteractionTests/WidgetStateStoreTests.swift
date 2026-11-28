import TerminalUICore
@testable import TerminalUIInteraction
import Testing

struct WidgetStateStoreTests {
    @Test func `reset clears all control kinds while preserving unrelated state`() throws {
        let states = WidgetStateStore()
        let field = Element.textField(id: "shared", value: "abc")
        let editor = Element.textEditor(id: "shared", value: "abc")
        let other = Element.textEditor(id: "other", value: "abc")
        let fieldKey = try #require(field.stateKey)
        let editorKey = try #require(editor.stateKey)
        #expect(fieldKey != editorKey)
        let keys = WidgetStateKey.Kind.allCases.map { WidgetStateKey($0, "shared") } + [fieldKey, editorKey]
        for element in [field, editor, other] { _ = respond(.left, to: element, in: states) }
        for key in keys { states[key].viewport.requestedOffset = 4 }
        states.reset(id: "shared")
        for key in keys { #expect(states[key].isEmpty) }
        #expect(respond(.character("!"), to: other, in: states) == .textChanged("other", "ab!c"))
    }

    @Test func `inactive eviction preserves active records and recent editor and viewport state`() throws {
        let states = WidgetStateStore(inactiveLimit: 1)
        let active = Element.textEditor(id: "active", value: "abc")
        let old = Element.textEditor(id: "old", value: "abc")
        let activeKey = try #require(active.stateKey)
        let oldKey = try #require(old.stateKey)
        let recentKey = WidgetStateKey(.scroll, "recent")
        _ = respond(.left, to: active, in: states)
        _ = respond(.left, to: old, in: states)
        states[oldKey].viewport.requestedOffset = 3
        states.evictInactive(excluding: [activeKey])
        states[recentKey].viewport.requestedOffset = 4
        states.evictInactive(excluding: [activeKey])
        #expect(states[oldKey].isEmpty)
        #expect(states[recentKey].viewport.requestedOffset == 4)
        states.evictInactive(excluding: [recentKey])
        #expect(respond(.character("!"), to: active, in: states) == .textChanged("active", "ab!c"))
    }

    private func respond(_ key: KeyEvent, to element: Element, in states: WidgetStateStore) -> UIAction? {
        states.respond(to: .key(key), on: element, focused: true, theme: Theme(), effects: SurfaceInputEffects())?.action
    }
}
