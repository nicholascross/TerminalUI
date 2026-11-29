import TerminalUIComponentRuntime
import TerminalUICore

/// A declarative value evaluated after its persistent properties have been installed.
@MainActor
public protocol TerminalView {
    associatedtype Body: TerminalView
    @ViewBuilder var body: Body { get }
    /// Compiler support for @TerminalComponent; applications should not call this directly.
    mutating func _installState(_ installation: StateInstallation)
}

/// Opts a view into retaining its resolved body across equivalent parent inputs.
/// Equivalence must cover all inputs to the body, including the sources of bindings and
/// the effects of captured callbacks. Reads through mounted state and application
/// dependencies can change independently and are observed by the runtime.
@MainActor
public protocol EquatableTerminalView: TerminalView {
    func hasSameInputs(as previous: Self) -> Bool
}

public extension EquatableTerminalView where Self: Equatable {
    func hasSameInputs(as previous: Self) -> Bool { self == previous }
}

private extension EquatableTerminalView {
    func hasSameErasedInputs(as previous: Any) -> Bool {
        guard let previous = previous as? Self else { return false }
        return hasSameInputs(as: previous)
    }
}

extension TerminalView {
    public mutating func _installState(_: StateInstallation) {}
}

extension TerminalView where Body == Never {
    public var body: Never { fatalError("Primitive views have no body") }
}

extension Never: TerminalView {
    public typealias Body = Never
}

/// Registers private persistent properties by stable declaration names.
@attached(member, names: named(_installState))
public macro TerminalComponent() = #externalMacro(module: "TerminalUIComponentMacros", type: "TerminalComponentMacro")

@MainActor
package protocol PrimitiveView: TerminalView where Body == Never {
    func lower(path: [CompositionAddress]) -> [Element]
}

@MainActor
package struct ViewDescriptor<View: TerminalView>: ComponentDescriptor {
    package let value: View
    package init(value: View) {
        self.value = value
    }
    package var componentType: ObjectIdentifier { ObjectIdentifier(View.self) }
    package func hasSameInputs(as previous: any ComponentDescriptor) -> Bool {
        guard let previous = previous as? Self, let comparable = value as? any EquatableTerminalView else { return false }
        return comparable.hasSameErasedInputs(as: previous.value)
    }
    package func body(context: AnyObject) -> Element {
        var installed = value
        installed._installState(StateInstallation(context: context as! MountContext))
        // Primitive reads belong to this component. Child bodies remain descriptors.
        if let primitive = installed as? any PrimitiveView { return rootElement(primitive.lower(path: [])) }
        return rootElement(lowerView(installed.body, path: []))
    }
}

@MainActor
package func lowerView<V: TerminalView>(_ view: V, path: [CompositionAddress] = []) -> [Element] {
    if let primitive = view as? any PrimitiveView { return primitive.lower(path: path) }
    var element = Element.component(ViewDescriptor(value: view))
    element.compositionPath = path
    return [element]
}

@MainActor
package func rootElement(_ elements: [Element]) -> Element {
    if elements.count == 1 { return elements[0] }
    return .column(elements)
}
