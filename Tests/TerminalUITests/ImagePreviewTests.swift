import Foundation
import TerminalUICore
import TerminalUIRendering
import Testing

struct ImagePreviewTests {
    // A 3 × 2 PNG with red, green and blue on top and white, black and white below.
    private let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAMAAAACCAIAAAASFvFNAAAAFElEQVR4nGP4z8DAAMH//4Pp//8BSskI+L7A/JIAAAAASUVORK5CYII=")!

    @Test func `sampling weights fractional source pixels and keeps upper and lower colors`() {
        let grid = UIEngine().renderGrid(.imagePreview(png: png, altText: "Fallback", width: 2, height: 1, mode: .sampled),
                                         width: 2, height: 1)
        #expect(grid.imagePlacements.isEmpty)
        #expect(grid.lines == ["▀▀"])
        #expect(grid[0, 0]?.style == TextStyle(foreground: .rgb(170, 85, 0), background: .rgb(170, 170, 170)))
        #expect(grid[1, 0]?.style == TextStyle(foreground: .rgb(0, 85, 170), background: .rgb(170, 170, 170)))
    }

    @Test func `fitting uses cell proportions without changing the preview allocation`() {
        let engine = UIEngine()
        let preview = Element.imagePreview(png: png, altText: "Fallback", width: 9, height: 3)
        let tallCells = engine.renderGrid(preview, width: 9, height: 3)
        #expect(tallCells.lines == Array(repeating: "▀▀▀▀▀▀▀▀▀", count: 3))
        #expect(tallCells.imagePlacements.first?.bounds.size == WidgetSize(width: 9, height: 3))

        engine.configureImageSampling(enabled: true, cellAspect: 1)
        let squareCells = engine.renderGrid(preview, width: 9, height: 3)
        #expect(squareCells.lines == Array(repeating: "▀▀▀▀▀    ", count: 3))
        #expect(squareCells.imagePlacements == tallCells.imagePlacements)

        let narrow = engine.renderGrid(preview, width: 3, height: 3)
        #expect(narrow.lines == ["▀▀▀", "▀▀▀", "   "])
    }

    @Test func `sampled previews reveal alt text on decode failure or with color disabled`() {
        let engine = UIEngine()
        let invalid = Element.imagePreview(png: png.prefix(20), altText: "Fallback", width: 9, height: 1, mode: .sampled)
        #expect(engine.renderGrid(invalid, width: 9, height: 1).lines == ["Fallback "])
        engine.configureImageSampling(enabled: false, cellAspect: nil)
        let preview = Element.imagePreview(png: png, altText: "Fallback", width: 9, height: 1, mode: .sampled)
        #expect(engine.renderGrid(preview, width: 9, height: 1).lines == ["Fallback "])
    }
}
