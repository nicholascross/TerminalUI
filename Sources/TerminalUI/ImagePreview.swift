import Foundation
import TerminalUICore

/// A PNG preview with a preferred size in terminal cells and a text fallback.
public struct ImagePreview: BuiltinView {
    public typealias Body = Never
    package let makeElement: () -> Element

    public init(png: Data, altText: String, width: Int, height: Int, mode: ImagePreviewMode = .auto) {
        makeElement = { .imagePreview(png: png, altText: altText, width: width, height: height, mode: mode) }
    }
}
