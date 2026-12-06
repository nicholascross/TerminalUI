import Foundation
import TerminalUICore

/// A flexible PNG preview with aspect ratio options and a text fallback.
public struct ImagePreview: BuiltinView {
    public typealias Body = Never
    package let makeElement: () -> Element

    public init(png: Data, altText: String, mode: ImagePreviewMode = .auto, aspectRatio: ImagePreviewAspectRatio = .fit) {
        makeElement = { .imagePreview(png: png, altText: altText, mode: mode, aspectRatio: aspectRatio) }
    }
}
