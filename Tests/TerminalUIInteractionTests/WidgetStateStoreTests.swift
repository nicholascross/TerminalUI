import TerminalUICore
@testable import TerminalUIInteraction
import Testing

struct WidgetStateStoreTests {
    @Test func `reset clears all control kinds while preserving unrelated state`() throws {
        let states = WidgetStateStore()
        let field = try #require(Element.textField(id: "shared", value: "").stateKey)
        let editor = try #require(Element.textEditor(id: "shared", value: "").stateKey)
        #expect(field != editor)
        let keys = WidgetStateKey.Kind.allCases.map { WidgetStateKey($0, "shared") } + [field, editor]
        let other = try #require(Element.textEditor(id: "other", value: "").stateKey)
        for key in keys {
            states[key].surface[Int.self] = 3
            states[key].viewport.requestedOffset = 4
        }
        states[other].surface[Int.self] = 2
        states.reset(id: "shared")
        for key in keys {
            #expect(states[key].isEmpty)
        }
        #expect(states[other].surface[Int.self] == 2)
    }

    @Test func `inactive eviction preserves active records and recent editor and viewport state`() throws {
        let states = WidgetStateStore(inactiveLimit: 1)
        let active = try #require(Element.textEditor(id: "active", value: "").stateKey)
        let old = try #require(Element.textEditor(id: "old", value: "").stateKey)
        states[active].surface[Int.self] = 1
        states[old].surface[Int.self] = 2
        states[old].viewport.requestedOffset = 3
        states.evictInactive(excluding: [active])
        states[WidgetStateKey(.scroll, "recent")].viewport.requestedOffset = 4
        states.evictInactive(excluding: [active])
        #expect(states[old].isEmpty)
        #expect(states[active].surface[Int.self] == 1)
        #expect(states[WidgetStateKey(.scroll, "recent")].viewport.requestedOffset == 4)
        states.evictInactive(excluding: [WidgetStateKey(.scroll, "recent")])
        #expect(states[active].surface[Int.self] == 1)
    }
}
