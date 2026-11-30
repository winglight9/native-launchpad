import AppKit

@MainActor
public final class IconCache: ObservableObject {
    public static let shared = IconCache()

    @Published private var images: [String: NSImage] = [:]
    private var loadingPaths = Set<String>()

    public init() {}

    public func icon(for path: String) -> NSImage? {
        if let cached = images[path] {
            return cached
        }
        loadIconIfNeeded(for: path)
        return nil
    }

    public func preload(paths: [String]) {
        for path in paths {
            loadIconIfNeeded(for: path)
        }
    }

    public func clear() {
        images.removeAll()
        loadingPaths.removeAll()
    }

    private func loadIconIfNeeded(for path: String) {
        guard images[path] == nil, !loadingPaths.contains(path) else { return }
        loadingPaths.insert(path)

        Task.detached(priority: .userInitiated) {
            let cgIcon: CGImage? = autoreleasepool {
                let icon = NSWorkspace.shared.icon(forFile: path)
                icon.size = NSSize(width: 256, height: 256)
                var rect = NSRect(origin: .zero, size: NSSize(width: 256, height: 256))
                return icon.cgImage(forProposedRect: &rect, context: nil, hints: nil)
            }

            await MainActor.run {
                self.loadingPaths.remove(path)
                if let cgIcon {
                    let rendered = NSImage(cgImage: cgIcon, size: NSSize(width: 256, height: 256))
                    self.images[path] = rendered
                } else {
                    let fallback = NSWorkspace.shared.icon(forFile: path)
                    fallback.size = NSSize(width: 256, height: 256)
                    self.images[path] = fallback
                }
            }
        }
    }
}
