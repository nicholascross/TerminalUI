/// Paints around real children using the same local drawing operations available to leaves.
/// The layout accounts for any space reserved by the decoration.
public struct ContainerDecoration {
    let insets: Insets
    package let background: ((inout SurfaceDrawing) -> Void)?
    package let foreground: ((inout SurfaceDrawing) -> Void)?
    let repaintAsUnit: Bool

    /// Backgrounds shared by several child allocations should be repainted with those children.
    public init(insets: Insets = .init(), repaintAsUnit: Bool = true,
                background: ((inout SurfaceDrawing) -> Void)? = nil,
                foreground: ((inout SurfaceDrawing) -> Void)? = nil) {
        self.insets = insets
        self.repaintAsUnit = repaintAsUnit
        self.background = background
        self.foreground = foreground
    }

    package init(widget: any CustomWidget) {
        self.init(repaintAsUnit: true, background: { $0.drawLegacyWidget(widget) })
    }
}
