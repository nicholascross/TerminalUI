import TerminalUIEngine
import Testing

/// Compiles against the product facade without importing or testing implementation modules.
struct FacadeCompatibilityTests {
    @Test func `qualified types support custom widgets input and encoding`() throws {
        let root: TerminalUIEngine.Element = .retainedSurface(FacadeWidget(), id: "probe", focusable: true)
            .width(.fill()).height(.fixed(1))
        let engine = TerminalUIEngine.UIEngine()
        #expect(engine.focus("probe", in: root))
        let grid: TerminalUIEngine.CellGrid = engine.renderGrid(root, width: 8, height: 1)
        #expect(grid.lines == ["probe   "])
        var decoder = TerminalUIEngine.InputDecoder()
        let keys: [TerminalUIEngine.KeyEvent] = decoder.feed([13])
        let action: TerminalUIEngine.UIAction? = try engine.handle(#require(keys.first), in: root)
        #expect(action == .activated("probe"))
        var encoder = TerminalUIEngine.FrameEncoder(capability: .none)
        #expect(encoder.prepare(grid).contains("probe"))
        encoder.commit()
        #expect(encoder.prepare(grid).isEmpty)
        encoder.commit()
    }

    @Test @MainActor func `application and host use the existing facade names`() {
        let app: any TerminalUIEngine.TerminalApplication = FacadeApplication()
        let configuration = TerminalUIEngine.TerminalConfiguration(mouseEnabled: true)
        let host = TerminalUIEngine.TerminalHost(configuration: configuration, theme: .terminalNative)
        let root = app.view()
        #expect(host.focus("done", in: root))
        #expect(host.focusedID == "done")
        host.keepVisible("done")
        host.resetState(for: "done")
        #expect(host.focusedID == nil)
        host.stop()
    }
}

private struct FacadeWidget: TerminalUIEngine.RetainedSurface, TerminalUIEngine.RetainedSurfacePlacement {
    func measure(_ context: TerminalUIEngine.SurfaceMeasurement, state: Void) -> TerminalUIEngine.WidgetSize {
        .init(width: min(5, context.width), height: 1)
    }

    func place(in context: TerminalUIEngine.SurfaceAllocation, state: inout Void) -> Self { self }

    func draw(in drawing: inout TerminalUIEngine.SurfaceDrawing) {
        drawing.write("probe", row: 0)
    }

    func respond(to event: TerminalUIEngine.TerminalEvent, context: TerminalUIEngine.SurfaceInput<Void>,
                 state: inout Void) -> TerminalUIEngine.UIEventResult? {
        event == .key(.enter) ? .rebuild(action: .activated("probe")) : nil
    }
}

@MainActor
private final class FacadeApplication: TerminalUIEngine.TerminalApplication {
    func view() -> TerminalUIEngine.Element {
        .button("Done", id: "done")
    }

    func handle(_: TerminalUIEngine.UIAction) {}
}
