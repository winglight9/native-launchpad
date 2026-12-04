import AppKit

@MainActor
public final class IconCache: ObservableObject {
    public static let shared = IconCache()

    @Published private var images: [String: NSImage] = [:]
    private var loadingPaths = Set<String>()
    private var pendingImages: [String: NSImage] = [:]
    private var flushTask: Task<Void, Never>?

    public init() {}

    public func icon(for path: String) -> NSImage? {
        if let cached = images[path] {
            return cached
        }
        loadIconIfNeeded(for: path)
        return nil
    }

    public func preload(paths: [String]) {
        let pathsToLoad = paths.filter { images[$0] == nil && !loadingPaths.contains($0) }
        guard !pathsToLoad.isEmpty else { return }
        for path in pathsToLoad {
            loadingPaths.insert(path)
        }

        Task.detached(priority: .userInitiated) {
            let batchSize = 16
            var start = 0
            while start < pathsToLoad.count {
                let end = min(start + batchSize, pathsToLoad.count)
                let slice = Array(pathsToLoad[start..<end])
                let renderedBatch: [(String, CGImage?)] = slice.map { path in
                    (path, Self.renderCGIcon(for: path))
                }

                await MainActor.run {
                    var updates: [String: NSImage] = [:]
                    updates.reserveCapacity(renderedBatch.count)
                    for (path, cgIcon) in renderedBatch {
                        self.loadingPaths.remove(path)
                        if let cgIcon {
                            updates[path] = NSImage(cgImage: cgIcon, size: NSSize(width: 256, height: 256))
                        } else {
                            let fallback = NSWorkspace.shared.icon(forFile: path)
                            fallback.size = NSSize(width: 256, height: 256)
                            updates[path] = fallback
                        }
                    }
                    self.images.merge(updates) { _, new in new }
                }

                start = end
            }
        }
    }

    public func clear() {
        flushTask?.cancel()
        flushTask = nil
        pendingImages.removeAll()
        images.removeAll()
        loadingPaths.removeAll()
    }

    private func loadIconIfNeeded(for path: String) {
        guard images[path] == nil, !loadingPaths.contains(path) else { return }
        loadingPaths.insert(path)

        Task.detached(priority: .userInitiated) {
            let cgIcon = Self.renderCGIcon(for: path)

            await MainActor.run {
                self.loadingPaths.remove(path)
                let image: NSImage
                if let cgIcon {
                    image = NSImage(cgImage: cgIcon, size: NSSize(width: 256, height: 256))
                } else {
                    let fallback = NSWorkspace.shared.icon(forFile: path)
                    fallback.size = NSSize(width: 256, height: 256)
                    image = fallback
                }
                self.pendingImages[path] = image
                self.scheduleFlush()
            }
        }
    }

    private func scheduleFlush() {
        guard flushTask == nil else { return }
        flushTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(16))
            self.flushTask = nil
            guard !self.pendingImages.isEmpty else { return }
            let batch = self.pendingImages
            self.pendingImages.removeAll(keepingCapacity: true)
            self.images.merge(batch) { _, new in new }
        }
    }

    private nonisolated static func renderCGIcon(for path: String) -> CGImage? {
        autoreleasepool {
            let icon = NSWorkspace.shared.icon(forFile: path)
            icon.size = NSSize(width: 256, height: 256)
            var rect = NSRect(origin: .zero, size: NSSize(width: 256, height: 256))
            return icon.cgImage(forProposedRect: &rect, context: nil, hints: nil)
        }
    }
}