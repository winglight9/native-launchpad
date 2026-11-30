import LaunchpadCore
import SwiftUI

struct FolderIconView: View {
    let folder: FolderItem
    let size: CGFloat
    @ObservedObject var iconCache: IconCache

    private var previewApps: [AppItem] {
        Array(folder.apps.prefix(9))
    }

    var body: some View {
        let cornerRadius = size * 0.225
        let padding = size * 0.11
        let spacing = size * 0.05
        let miniSize = (size - padding * 2 - spacing * 2) / 3

        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(.ultraThinMaterial)
                .environment(\.colorScheme, .dark)
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(.black.opacity(0.18))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(.white.opacity(0.08))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.42), .white.opacity(0.14)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1.0
                        )
                )

            VStack(spacing: spacing) {
                ForEach(0..<3, id: \.self) { row in
                    HStack(spacing: spacing) {
                        ForEach(0..<3, id: \.self) { col in
                            let index = row * 3 + col
                            if index < previewApps.count {
                                AppThumbnailImage(
                                    path: previewApps[index].path,
                                    size: miniSize,
                                    iconCache: iconCache
                                )
                            } else {
                                Color.clear
                                    .frame(width: miniSize, height: miniSize)
                            }
                        }
                    }
                }
            }
            .padding(padding)
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
    }
}

struct AppThumbnailImage: View {
    let path: String
    let size: CGFloat
    @ObservedObject var iconCache: IconCache

    var body: some View {
        Group {
            if let nsImage = iconCache.icon(for: path) {
                Image(nsImage: nsImage)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else {
                RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                    .fill(.white.opacity(0.15))
            }
        }
        .frame(width: size, height: size)
    }
}
