import TerminalUICore
@testable import TerminalUIInteraction
import Testing

struct WidgetStateStoreTests {
    @Test func `reset clears all control kinds while preserving unrelated state`() {
        let states = WidgetStateStore()
        for kind in WidgetStateKey.Kind.allCases {
            states[WidgetStateKey(kind, "shared")].editor.caret = 3
            states[WidgetStateKey(kind, "shared")].viewport.offset = 4
        }
        states[WidgetStateKey(.editor, "other")].editor.selection = 2
        states.reset(id: "shared")
        for kind in WidgetStateKey.Kind.allCases {
            #expect(states[WidgetStateKey(kind, "shared")] == WidgetState())
        }
        #expect(states[WidgetStateKey(.editor, "other")].editor.selection == 2)
    }

    @Test func `inactive eviction preserves active records and recent editor and viewport state`() {
        let states = WidgetStateStore(inactiveLimit: 1)
        states[WidgetStateKey(.editor, "active")].editor.caret = 1
        states[WidgetStateKey(.editor, "old")].editor.caret = 2
        states[WidgetStateKey(.editor, "old")].viewport.offset = 3
        states.evictInactive(excluding: [WidgetStateKey(.editor, "active")])
        states[WidgetStateKey(.scroll, "recent")].viewport.offset = 4
        states.evictInactive(excluding: [WidgetStateKey(.editor, "active")])
        #expect(states[WidgetStateKey(.editor, "old")] == WidgetState())
        #expect(states[WidgetStateKey(.editor, "active")].editor.caret == 1)
        #expect(states[WidgetStateKey(.scroll, "recent")].viewport.offset == 4)
        states.evictInactive(excluding: [WidgetStateKey(.scroll, "recent")])
        #expect(states[WidgetStateKey(.editor, "active")].editor.caret == 1)
    }
}
