import SwiftUI
import UIKit
import AVFoundation
import WebKit
import AnixCore

/// Cached remote image backed by `RemoteImageLoader` + `ImageCache`.
/// Supports transparent PNG/WebP (`showsBackground: false`) and multi-frame GIF/WebP/APNG animations.
struct AsyncPosterImage: View {
    let urlString: String
    var contentMode: ContentMode = .fill
    var showsPlaceholderIcon: Bool = true
    var showsBackground: Bool = true
    /// Which part of the artwork stays visible when `.fill` crops it.
    var alignment: Alignment = .center

    @StateObject private var loader = RemoteImageLoader()
    @State private var isVisible = false

    var body: some View {
        Color.clear
            .overlay {
                ZStack {
                    if showsBackground {
                        placeholder
                    }

                    if let image = loader.image {
                        Group {
                            if image.images != nil {
                                AnimatedUIImageView(image: image, contentMode: contentMode == .fill ? .scaleAspectFill : .scaleAspectFit)
                            } else {
                                Image(uiImage: image)
                                    .resizable()
                                    .aspectRatio(contentMode: contentMode)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
                        .opacity(isVisible ? 1 : 0)
                        .id(ObjectIdentifier(image))
                        .onAppear {
                            withAnimation(.easeOut(duration: 0.22)) {
                                isVisible = true
                            }
                        }
                    }
                }
            }
            .clipped()
            .onAppear {
                loader.load(urlString: urlString)
            }
            .onChange(of: urlString) { newValue in
                isVisible = false
                loader.load(urlString: newValue)
            }
            .accessibilityHidden(true)
    }

    private var placeholder: some View {
        Rectangle()
            .fill(AnixColors.surface)
            .overlay {
                if showsPlaceholderIcon && loader.image == nil && !loader.isLoading {
                    Image(systemName: "photo")
                        .font(.system(size: 18, weight: .regular))
                        .foregroundStyle(AnixColors.textTertiary)
                }
            }
    }
}

/// Wraps `UIImageView` so multi-frame `UIImage.animatedImage` plays smoothly inside SwiftUI.
struct AnimatedUIImageView: UIViewRepresentable {
    let image: UIImage
    var contentMode: UIView.ContentMode = .scaleAspectFill

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = contentMode
        view.clipsToBounds = true
        view.backgroundColor = .clear
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return view
    }

    func updateUIView(_ uiView: UIImageView, context: Context) {
        uiView.contentMode = contentMode
        if uiView.image !== image {
            uiView.image = image
            if image.images != nil {
                uiView.startAnimating()
            }
        }
    }
}

/// Muted, seamlessly looping MP4/MOV/WebM video for animated avatars and covers (`avatar_animation`, `cover_animation`).
/// Uses `WKWebView` for `.webm` (which `AVPlayer` cannot decode natively on iOS) and `AVQueuePlayer` for MP4/MOV/M4V.
struct LoopVideoView: View {
    let urlString: String

    var body: some View {
        if AnixMediaURL.isWebM(urlString) {
            WebMVideoLoopView(urlString: urlString)
                .allowsHitTesting(false)
        } else {
            NativeLoopVideoView(urlString: urlString)
                .allowsHitTesting(false)
        }
    }
}

private struct NativeLoopVideoView: UIViewRepresentable {
    let urlString: String

    func makeUIView(context: Context) -> LoopVideoPlayerUIView {
        let view = LoopVideoPlayerUIView()
        view.configure(urlString: urlString)
        return view
    }

    func updateUIView(_ uiView: LoopVideoPlayerUIView, context: Context) {
        uiView.configure(urlString: urlString)
    }

    static func dismantleUIView(_ uiView: LoopVideoPlayerUIView, coordinator: ()) {
        uiView.teardown()
    }
}

private struct WebMVideoLoopView: UIViewRepresentable {
    let urlString: String

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.backgroundColor = .clear
        webView.isUserInteractionEnabled = false
        load(urlString, into: webView)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if uiView.accessibilityIdentifier != urlString {
            load(urlString, into: uiView)
        }
    }

    private func load(_ urlString: String, into webView: WKWebView) {
        webView.accessibilityIdentifier = urlString
        let escaped = urlString
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
        let html = """
        <!doctype html>
        <html>
        <head>
        <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
        <style>html,body{margin:0;padding:0;background:transparent;overflow:hidden;width:100%;height:100%;}video{width:100%;height:100%;object-fit:cover;display:block;}</style>
        </head>
        <body>
        <video autoplay loop muted playsinline src="\(escaped)"></video>
        </body>
        </html>
        """
        webView.loadHTMLString(html, baseURL: nil)
    }
}

final class LoopVideoPlayerUIView: UIView {
    private var currentURL: String?
    private var queuePlayer: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var playerLayer: AVPlayerLayer?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        clipsToBounds = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        playerLayer?.frame = bounds
    }

    func configure(urlString: String) {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != currentURL else { return }
        teardown()
        currentURL = trimmed
        guard !trimmed.isEmpty, let url = URL(string: trimmed) else { return }

        let asset = AVURLAsset(
            url: url,
            options: ["AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": AnixClient.defaultUserAgent]]
        )
        let item = AVPlayerItem(asset: asset)
        let player = AVQueuePlayer()
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.actionAtItemEnd = .none

        let looper = AVPlayerLooper(player: player, templateItem: item)
        let layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resizeAspectFill
        layer.frame = bounds
        self.layer.addSublayer(layer)

        self.queuePlayer = player
        self.looper = looper
        self.playerLayer = layer
        player.play()
    }

    func teardown() {
        queuePlayer?.pause()
        looper?.disableLooping()
        playerLayer?.removeFromSuperlayer()
        queuePlayer = nil
        looper = nil
        playerLayer = nil
        currentURL = nil
    }
}

/// Helper to distinguish looping video URLs from animated GIF/WebP image URLs.
enum AnixMediaURL {
    static func isWebM(_ urlString: String) -> Bool {
        let lower = urlString.lowercased()
        let path = lower.split(separator: "?").first.map(String.init) ?? lower
        return path.hasSuffix(".webm")
    }

    static func isNativeVideo(_ urlString: String) -> Bool {
        let lower = urlString.lowercased()
        let path = lower.split(separator: "?").first.map(String.init) ?? lower
        return path.hasSuffix(".mp4") || path.hasSuffix(".mov") || path.hasSuffix(".m4v")
    }

    static func isVideo(_ urlString: String) -> Bool {
        isNativeVideo(urlString) || isWebM(urlString)
    }
}
