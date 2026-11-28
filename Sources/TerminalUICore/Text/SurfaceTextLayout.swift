/// A paragraph's immutable source and its most recent wrapping. The engine's resource
/// budget still controls how long wrapping stays cached.
public final class SurfaceTextLayout {
    public enum Rows {
        case plain(WrappedText)
        case styled(WrappedStyledText)
    }

    private let resolveEntry: (SurfaceResources, Int?, Bool, TextLayoutCache.Entry?) -> TextLayoutCache.Entry
    private weak var resources: SurfaceResources?
    private weak var previous: TextLayoutCache.Entry?

    public init(_ text: String) {
        resolveEntry = { resources, width, tracksSource, previous in
            resources.textLayouts.entry(text, width: width, tracksSource: tracksSource, reusing: previous)
        }
    }

    public init(_ spans: [TextSpan]) {
        resolveEntry = { resources, width, tracksSource, previous in
            resources.textLayouts.entry(spans, width: width, tracksSource: tracksSource, reusing: previous)
        }
    }

    public func wrap(width: Int?, tracksSource: Bool = false, using resources: SurfaceResources) -> Rows {
        let entry = resolveEntry(resources, width, tracksSource, self.resources === resources ? previous : nil)
        self.resources = resources
        previous = entry
        switch entry.layout {
        case let .plain(layout): return .plain(layout)
        case let .styled(layout): return .styled(layout)
        }
    }
}
