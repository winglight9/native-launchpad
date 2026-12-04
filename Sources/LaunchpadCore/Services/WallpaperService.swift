import AppKit
import CoreImage

@MainActor
public final class WallpaperService: ObservableObject {
    public static let shared = WallpaperService()

    @Published public private(set) var blurredWallpaper: NSImage?
    private var lastKey: String?
    private var cache: [String: NSImage] = [:]
    private var cacheOrder: [String] = []
    private var loadingKeys = Set<String>()
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private let maxCacheEntries = 6

    public init() {}

    public func preloadAllScreens() {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }

        var jobs: [(key: String, url: URL, isMain: Bool)] = []
        let mainScreen = NSScreen.main ?? screens.first

        for screen in screens {
            let key = cacheKey(for: screen)
            if let cached = cache[key] {
                if screen == mainScreen && blurredWallpaper == nil {
                    lastKey = key
                    blurredWallpaper = cached
                }
                continue
            }
            guard !loadingKeys.contains(key),
                  let url = NSWorkspace.shared.desktopImageURL(for: screen) else {
                continue
            }
            loadingKeys.insert(key)
            jobs.append((key: key, url: url, isMain: screen == mainScreen))
        }

        guard !jobs.isEmpty else { return }
        let context = ciContext

        Task.detached(priority: .utility) {
            for job in jobs {
                let cgResult = Self.renderBlurredWallpaper(from: job.url, context: context)
                await MainActor.run {
                    self.loadingKeys.remove(job.key)
                    guard let cgResult else { return }
                    let rendered = NSImage(
                        cgImage: cgResult,
                        size: NSSize(width: cgResult.width, height: cgResult.height)
                    )
                    self.storeInCache(rendered, forKey: job.key)
                    if job.isMain && (self.lastKey == nil || self.lastKey == job.key) && self.blurredWallpaper == nil {
                        self.lastKey = job.key
                        self.blurredWallpaper = rendered
                    }
                }
            }
        }
    }

    public func updateWallpaper(for screen: NSScreen?) {
        let targetScreen = screen ?? NSScreen.main ?? NSScreen.screens.first
        guard let targetScreen else { return }

        let url = NSWorkspace.shared.desktopImageURL(for: targetScreen)
        let key = cacheKey(for: targetScreen, url: url)

        if key == lastKey, blurredWallpaper != nil {
            return
        }
        lastKey = key

        if let cached = cache[key] {
            blurredWallpaper = cached
            return
        }

        guard let url else {
            blurredWallpaper = nil
            return
        }

        guard !loadingKeys.contains(key) else { return }
        loadingKeys.insert(key)

        let context = ciContext
        Task.detached(priority: .utility) {
            let cgResult = Self.renderBlurredWallpaper(from: url, context: context)
            await MainActor.run {
                self.loadingKeys.remove(key)
                if let cgResult {
                    let rendered = NSImage(
                        cgImage: cgResult,
                        size: NSSize(width: cgResult.width, height: cgResult.height)
                    )
                    self.storeInCache(rendered, forKey: key)
                    if self.lastKey == key {
                        self.blurredWallpaper = rendered
                    }
                } else if self.lastKey == key {
                    self.blurredWallpaper = nil
                }
            }
        }
    }

    private func cacheKey(for screen: NSScreen, url: URL? = nil) -> String {
        let resolvedURL = url ?? NSWorkspace.shared.desktopImageURL(for: screen)
        let screenID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.stringValue ?? "main"
        return "\(screenID)|\(resolvedURL?.absoluteString ?? "none")"
    }

    private func storeInCache(_ image: NSImage, forKey key: String) {
        if cache[key] == nil {
            cacheOrder.append(key)
        }
        cache[key] = image
        while cacheOrder.count > maxCacheEntries {
            let oldest = cacheOrder.removeFirst()
            cache.removeValue(forKey: oldest)
        }
    }

    private nonisolated static func renderBlurredWallpaper(from url: URL, context: CIContext) -> CGImage? {
        guard let ciImage = CIImage(contentsOf: url) else { return nil }
        let extent = ciImage.extent
        guard extent.width > 0, extent.height > 0 else { return nil }

        let maxDim: CGFloat = 960
        let scale = min(1.0, maxDim / max(extent.width, extent.height))
        let scaled = ciImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let targetExtent = scaled.extent

        var inputForBlur = scaled
        if let colorFilter = CIFilter(name: "CIColorControls") {
            colorFilter.setValue(scaled, forKey: kCIInputImageKey)
            colorFilter.setValue(1.16, forKey: kCIInputSaturationKey)
            colorFilter.setValue(0.02, forKey: kCIInputBrightnessKey)
            if let enhanced = colorFilter.outputImage {
                inputForBlur = enhanced
            }
        }

        let clamped = inputForBlur.clampedToExtent()
        guard let blurFilter = CIFilter(name: "CIGaussianBlur") else { return nil }
        blurFilter.setValue(clamped, forKey: kCIInputImageKey)
        blurFilter.setValue(15.0, forKey: kCIInputRadiusKey)

        guard let output = blurFilter.outputImage?.cropped(to: targetExtent) else { return nil }
        return context.createCGImage(output, from: targetExtent)
    }
}