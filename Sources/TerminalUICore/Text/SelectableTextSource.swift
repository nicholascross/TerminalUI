/// Supplies the text behind cell source ranges and determines whether a selection survives a rebuild.
public protocol SelectableTextSource {
    func hasSameSource(as other: any SelectableTextSource) -> Bool
    func text(in range: Range<Int>) -> String?
}
