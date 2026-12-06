import TerminalUICore
import TerminalUIRendering

/// Commits a frame only after the injected transport accepts the complete output.
struct TerminalFrameWriter {
    private var encoder: FrameEncoder
    private let write: @Sendable ([UInt8]) async throws -> Void
    private var graphics = KittyGraphics()
    private var uncertainImageIDs: Set<UInt32> = []

    init(encoder: FrameEncoder, write: @escaping @Sendable ([UInt8]) async throws -> Void) {
        self.encoder = encoder
        self.write = write
    }

    mutating func invalidate() { encoder.discard() }

    mutating func acceptGraphicsReply(imageID: UInt32, success: Bool) -> Bool {
        if imageID == KittyGraphics.queryID {
            guard success, !graphics.supported else { return false }
            graphics.supported = true
            return true
        }
        return !success && graphics.reject(imageID)
    }

    var imageCleanupBytes: [UInt8] {
        Array(graphics.imageIDs.union(uncertainImageIDs).sorted().map { KittyGraphics.delete($0) }.joined().utf8)
    }

    mutating func removeImages() async throws {
        let bytes = imageCleanupBytes
        if !bytes.isEmpty { try await write(bytes) }
        graphics.removePlacements()
        uncertainImageIDs.removeAll()
    }

    mutating func writeFrame(_ frame: CellGrid) async throws {
        var cells = frame
        let previousImages = graphics.imageIDs
        let changes = graphics.prepare(&cells)
        let cleanup = uncertainImageIDs.sorted().map { KittyGraphics.delete($0) }.joined()
        let bytes = Array((cleanup + changes.deletions + encoder.prepare(cells) + changes.placements).utf8)
        do {
            try await write(bytes)
            encoder.commit()
            uncertainImageIDs.removeAll()
        } catch {
            encoder.discard()
            uncertainImageIDs.formUnion(previousImages)
            uncertainImageIDs.formUnion(graphics.imageIDs)
            graphics.removePlacements()
            throw error
        }
    }
}
