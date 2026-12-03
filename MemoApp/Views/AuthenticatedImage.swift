import SwiftUI

struct AuthenticatedImage: View {
    @EnvironmentObject private var store: AppStore

    let path: String
    var contentMode: ContentMode = .fill

    @State private var uiImage: UIImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let uiImage {
                Image(uiImage: uiImage)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else if failed {
                ZStack {
                    Color(uiColor: .tertiarySystemFill)
                    Image(systemName: "photo")
                        .foregroundStyle(.secondary)
                }
            } else {
                ZStack {
                    Color(uiColor: .tertiarySystemFill)
                    ProgressView()
                }
            }
        }
        .task(id: path) {
            guard let session = store.session else { return }
            uiImage = nil
            failed = false
            let loaded = await AuthenticatedImageLoader.shared.load(
                path: path,
                baseURL: session.serverURL,
                token: session.token
            )
            if !Task.isCancelled {
                if let loaded {
                    uiImage = loaded
                } else {
                    failed = true
                }
            }
        }
    }
}

struct ImagePreviewItem: Identifiable {
    let id = UUID()
    let path: String
}

struct FullscreenImageSheet: View {
    @Environment(\.dismiss) private var dismiss
    let path: String

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            AuthenticatedImage(path: path, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(20)
            }
        }
    }
}
