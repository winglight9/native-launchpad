import AppKit
import CoreImage

@MainActor
public final class WallpaperService: ObservableObject {
    public static let shared = WallpaperService()

    @Published public private(set) var blurredWallpaper: NSImage?
    private var lastKey: String?
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    public init() {}

    public func updateWallpaper(for screen: NSScreen?) {
        let targetScreen = screen ?? NSScreen.main ?? NSScreen.screens.first
        guard let targetScreen else { return }

        let url = NSWorkspace.shared.desktopImageURL(for: targetScreen)
        let screenID = (targetScreen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.stringValue ?? "main"
        let cacheKey = "\(screenID)|\(url?.absoluteString ?? "none")"

        if cacheKey == lastKey, blurredWallpaper != nil {
            return
        }
        lastKey = cacheKey

        guard let url else {
            blurredWallpaper = nil
            return
        }

        let context = ciContext
        Task.detached(priority: .utility) {
            let cgResult = Self.renderBlurredWallpaper(from: url, context: context)
            await MainActor.run {
                if let cgResult {
                    self.blurredWallpaper = NSImage(
                        cgImage: cgResult,
                        size: NSSize(width: cgResult.width, height: cgResult.height)
                    )
                } else {
                    self.blurredWallpaper = nil
                }
            }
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
