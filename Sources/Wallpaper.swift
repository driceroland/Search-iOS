import SwiftUI
import PhotosUI

// A picture of one's own behind New tab, as Lens has (Kalyan, 3 Dec). None
// unless one is chosen in Settings. Kept on this iPhone only, as a file
// beside the session: never synced, never sent anywhere.

@MainActor
final class Wallpaper: ObservableObject {
    static let shared = Wallpaper()

    @Published private(set) var image: UIImage?

    private let file = Store.file("wallpaper.jpg")

    private init() {
        image = (try? Data(contentsOf: file)).flatMap(UIImage.init(data:))
    }

    /// A picture from the library, made no bigger than the screen needs.
    func set(_ data: Data) {
        guard let picked = UIImage(data: data) else { return }
        let screen = UIScreen.main.bounds.size
        let scale = UIScreen.main.scale
        let longest = max(screen.width, screen.height) * scale
        let ratio = min(1, longest / max(picked.size.width * picked.scale, picked.size.height * picked.scale))
        let size = CGSize(width: picked.size.width * picked.scale * ratio, height: picked.size.height * picked.scale * ratio)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            picked.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let jpeg = small.jpegData(compressionQuality: 0.85) else { return }
        try? jpeg.write(to: file, options: .atomic)
        image = small
    }

    func remove() {
        try? FileManager.default.removeItem(at: file)
        image = nil
    }
}

/// Behind New tab's tiles: the picture, darkened enough for white words.
/// Never takes a touch: a tap still goes to what is under it.
struct WallpaperLayer: View {
    let image: UIImage

    var body: some View {
        Color.clear
            .overlay {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            }
            .clipped()
            .overlay {
                LinearGradient(
                    colors: [.black.opacity(0.18), .black.opacity(0.28), .black.opacity(0.5)],
                    startPoint: .top, endPoint: .bottom
                )
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Settings' row: choose a picture, or take it away.
struct WallpaperRow: View {
    @ObservedObject private var wallpaper = Wallpaper.shared
    @State private var pick: PhotosPickerItem?

    var body: some View {
        PhotosPicker(selection: $pick, matching: .images, photoLibrary: .shared()) {
            HStack {
                Text(wallpaper.image == nil ? "Choose a Wallpaper…" : "Change Wallpaper…")
                    .foregroundStyle(Palette.ink)
                Spacer()
                if let image = wallpaper.image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 28, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
            }
        }
        .onChange(of: pick) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    wallpaper.set(data)
                }
                pick = nil
            }
        }
        if wallpaper.image != nil {
            Button("Remove Wallpaper", role: .destructive) {
                withAnimation(Motion.quick) { wallpaper.remove() }
            }
        }
    }
}

extension EnvironmentValues {
    /// New tab is over a wallpaper: its words go white, with a shadow.
    @Entry var papered = false
}

/// Words over New tab: grey on the page, white with a soft shadow over a
/// wallpaper, whatever the picture.
struct OverPaper: ViewModifier {
    @Environment(\.papered) private var papered
    var muted = false

    func body(content: Content) -> some View {
        if papered {
            content
                .foregroundStyle(.white.opacity(muted ? 0.85 : 1))
                .shadow(color: .black.opacity(0.45), radius: 4, y: 1)
        } else {
            content.foregroundStyle(muted ? Palette.muted : Palette.ink)
        }
    }
}
