package struct WidgetStateKey: Hashable {
    package enum Kind: String, CaseIterable {
        case scroll
        case layoutWidth
        case layoutHeight
    }

    private enum Namespace: Hashable {
        case operation(Kind)
        case surface(ObjectIdentifier, AnyHashable?)
    }

    private let namespace: Namespace
    package var retentionOrder: String {
        switch namespace {
        case let .operation(kind): kind.rawValue
        case let .surface(type, variant): "\(type):\(String(describing: variant))"
        }
    }
    package let id: String

    package init(_ kind: Kind, _ id: String) {
        namespace = .operation(kind)
        self.id = id
    }

    package init(surface: any ElementSurface.Type, variant: AnyHashable?, id: String) {
        namespace = .surface(ObjectIdentifier(surface), variant)
        self.id = id
    }
}
