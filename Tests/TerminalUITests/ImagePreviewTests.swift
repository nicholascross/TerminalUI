import Foundation
import TerminalUICore
import TerminalUIRendering
import Testing

struct ImagePreviewTests {
    // A 3 × 2 PNG with red, green and blue on top and white, black and white below.
    private let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAMAAAACCAIAAAASFvFNAAAAFElEQVR4nGP4z8DAAMH//4Pp//8BSskI+L7A/JIAAAAASUVORK5CYII=")!

    @Test func `sampling weights fractional source pixels and keeps upper and lower colors`() {
        let grid = UIEngine().renderGrid(.imagePreview(png: png, altText: "Fallback", mode: .sampled),
                                         width: 2, height: 1)
        #expect(grid.imagePlacements.isEmpty)
        #expect(grid.lines == ["▀▀"])
        #expect(grid[0, 0]?.style == TextStyle(foreground: .rgb(170, 85, 0), background: .rgb(170, 170, 170)))
        #expect(grid[1, 0]?.style == TextStyle(foreground: .rgb(0, 85, 170), background: .rgb(170, 170, 170)))
    }

    @Test func `fitting uses cell proportions without changing the preview allocation`() {
        let engine = UIEngine()
        let preview = Element.imagePreview(png: png, altText: "Fallback")
        let tallCells = engine.renderGrid(preview, width: 9, height: 3)
        #expect(tallCells.lines == Array(repeating: "▀▀▀▀▀▀▀▀▀", count: 3))
        #expect(tallCells.imagePlacements.first?.bounds.size == WidgetSize(width: 9, height: 3))
        #expect(tallCells.imagePlacements.first?.imageSize == WidgetSize(width: 9, height: 3))

        engine.configureImageSampling(enabled: true, cellAspect: 1)
        let squareCells = engine.renderGrid(preview, width: 9, height: 3)
        #expect(squareCells.lines == Array(repeating: "▀▀▀▀▀    ", count: 3))
        #expect(squareCells.imagePlacements.first?.bounds == tallCells.imagePlacements.first?.bounds)
        #expect(squareCells.imagePlacements.first?.imageSize == WidgetSize(width: 5, height: 3))

        let narrow = engine.renderGrid(preview, width: 3, height: 3)
        #expect(narrow.lines == ["▀▀▀", "▀▀▀", "   "])
    }

    @Test func `filling samples the centre crop even when the output size stays the same`() {
        let engine = UIEngine()
        let fit = Element.imagePreview(png: png, altText: "Fallback", aspectRatio: .fit)
        let fill = Element.imagePreview(png: png, altText: "Fallback", aspectRatio: .fill)
        let fitted = engine.renderGrid(fit, width: 1, height: 1)
        #expect(fitted[0, 0]?.style == TextStyle(foreground: .rgb(85, 85, 85), background: .rgb(170, 170, 170)))
        #expect(fitted.imagePlacements.first?.crop == nil)

        let filled = engine.renderGrid(fill, width: 1, height: 1)
        #expect(filled[0, 0]?.style == TextStyle(foreground: .rgb(0, 255, 0), background: .rgb(0, 0, 0)))
        #expect(filled.imagePlacements.first?.imageSize == fitted.imagePlacements.first?.imageSize)
        #expect(filled.imagePlacements.first?.crop?.x == 1)
        #expect(filled.imagePlacements.first?.crop?.width == 1)

        let wide = engine.renderGrid(fill, width: 6, height: 1)
        #expect(wide.lines == ["▀▀▀▀▀▀"])
        #expect(wide.imagePlacements.first?.crop?.height == 1)
        #expect(wide.imagePlacements.first?.imageSize == WidgetSize(width: 6, height: 1))
    }

    @Test func `previews share the size assigned by a stack with sibling views`() {
        let preview = Element.imagePreview(png: png, altText: "Fallback")
        let children: [Element] = [.text("Header"), preview, .text("Footer")]
        for stack in [Element.column(children), .layout(StackLayout(axis: .vertical), children: children)] {
            let engine = UIEngine()
            let wide = engine.renderGrid(stack, width: 12, height: 6)
            #expect(wide.imagePlacements.first?.bounds == MouseRect(column: 0, row: 1, width: 12, height: 4))
            #expect(wide.lines.last == "Footer      ")
            let narrow = engine.renderGrid(stack, width: 6, height: 4)
            #expect(narrow.imagePlacements.first?.bounds == MouseRect(column: 0, row: 1, width: 6, height: 2))
            #expect(narrow.lines.last == "Footer")
        }
    }

    @Test func `explicit size rules constrain the preview allocation`() {
        let preview = Element.imagePreview(png: png, altText: "Fallback")
            .width(.fit(maximum: 8))
            .height(.fixed(2))
        let stack = Element.layout(StackLayout(axis: .vertical), children: [preview])
        let grid = UIEngine().renderGrid(stack, width: 12, height: 6)
        #expect(grid.imagePlacements.first?.bounds == MouseRect(column: 0, row: 0, width: 3, height: 2))
    }

    @Test func `sampled previews reveal alt text on decode failure or with color disabled`() {
        let engine = UIEngine()
        let invalid = Element.imagePreview(png: png.prefix(33), altText: "Fallback", mode: .sampled, aspectRatio: .fill)
        #expect(engine.renderGrid(invalid, width: 9, height: 1).lines == ["Fallback "])
        engine.configureImageSampling(enabled: false, cellAspect: nil)
        let preview = Element.imagePreview(png: png, altText: "Fallback", mode: .sampled)
        #expect(engine.renderGrid(preview, width: 9, height: 1).lines == ["Fallback "])
    }
}
