import Foundation
import TerminalUICore

/// Tracks the PNGs and placements owned by this host on the current terminal screen.
struct KittyGraphics {
    static let queryID = UInt32.max
    static var query: String { command("a=q,i=\(queryID),f=24,s=1,v=1,t=d;AAAA") }

    private struct Displayed {
        let id: UInt32
        let preview: ImagePlacement

        func matches(_ other: ImagePlacement) -> Bool {
            preview.bounds == other.bounds && preview.imageSize == other.imageSize
                && preview.crop == other.crop && preview.png == other.png
        }
    }

    private var displayed: [Displayed] = []
    private var rejected: Set<Data> = []
    private var nextID = UInt32.random(in: 1 ..< queryID)
    var supported = false

    var imageIDs: Set<UInt32> { Set(displayed.map(\.id)) }

    mutating func reject(_ id: UInt32) -> Bool {
        guard let image = displayed.first(where: { $0.id == id }) else { return false }
        return rejected.insert(image.preview.png).inserted
    }

    mutating func removePlacements() { displayed.removeAll() }

    mutating func prepare(_ frame: inout CellGrid) -> (deletions: String, placements: String) {
        guard supported else { return ("", "") }
        // Keep a rejected PNG in fallback mode while its preview remains on screen.
        if !rejected.isEmpty {
            rejected = rejected.filter { png in frame.imagePlacements.contains { $0.png == png } }
        }
        let previews = frame.imagePlacements.filter { !rejected.contains($0.png) }
        var remaining = displayed
        var next: [Displayed] = []
        var changed: [ImagePlacement] = []
        for preview in previews {
            frame.hideImageFallback(preview)
            if let index = remaining.firstIndex(where: { $0.matches(preview) }) {
                next.append(remaining.remove(at: index))
            } else {
                changed.append(preview)
            }
        }
        var deletions = "", placements = ""
        for preview in changed {
            let bounds = preview.bounds
            let size = preview.imageSize
            var options = "q=1,c=\(size.width),r=\(size.height),C=1,z=0"
            if let crop = preview.crop {
                options += ",x=\(crop.x),y=\(crop.y),w=\(crop.width),h=\(crop.height)"
            }
            placements += "\u{1b}[\(bounds.row + 1);\(bounds.column + 1)H"
            if let index = remaining.firstIndex(where: { $0.preview.png == preview.png }) {
                let image = remaining.remove(at: index)
                deletions += Self.delete(image.id, freeData: false)
                placements += Self.command("a=p,i=\(image.id),\(options)")
                next.append(Displayed(id: image.id, preview: preview))
            } else {
                let id = nextID
                nextID = id == Self.queryID - 1 ? 1 : id + 1
                placements += Self.upload(preview.png, controls: "a=T,t=d,f=100,i=\(id),\(options)")
                next.append(Displayed(id: id, preview: preview))
            }
        }
        for image in remaining { deletions += Self.delete(image.id) }
        if !placements.isEmpty { placements += "\u{1b}[1;1H" }
        displayed = next
        return (deletions, placements)
    }

    static func delete(_ id: UInt32, freeData: Bool = true) -> String {
        command("a=d,d=\(freeData ? "I" : "i"),i=\(id),q=2")
    }

    private static func command(_ controls: String) -> String { "\u{1b}_G\(controls)\u{1b}\\" }

    private static func upload(_ png: Data, controls: String) -> String {
        let payload = png.base64EncodedString().utf8
        var result = ""
        var start = payload.startIndex
        while start < payload.endIndex {
            let end = payload.index(start, offsetBy: 4096, limitedBy: payload.endIndex) ?? payload.endIndex
            let more = end < payload.endIndex ? 1 : 0
            let header = start == payload.startIndex ? "\(controls),m=\(more)" : "q=1,m=\(more)"
            result += command("\(header);\(String(decoding: payload[start ..< end], as: UTF8.self))")
            start = end
        }
        return result
    }
}
