import Foundation
import UIKit
import ImageIO

public final class ImageCache {
    public static let shared = ImageCache()

    private let cache: NSCache<NSURL, UIImage> = {
        let c = NSCache<NSURL, UIImage>()
        c.countLimit = 250
        c.totalCostLimit = 80 * 1024 * 1024
        return c
    }()

    private init() {}

    public func image(for url: URL) -> UIImage? {
        cache.object(forKey: url as NSURL)
    }

    public func insert(_ image: UIImage, for url: URL) {
        let frames = max(image.images?.count ?? 1, 1)
        let cost = Int(image.size.width * image.size.height * image.scale * 4) * min(frames, 12)
        cache.setObject(image, forKey: url as NSURL, cost: max(cost, 1))
    }

    public func removeAll() {
        cache.removeAllObjects()
    }

    /// Decodes static images AND multi-frame animated GIF / WebP / APNG via ImageIO.
    public static func decodeImage(data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return UIImage(data: data)
        }
        let count = CGImageSourceGetCount(source)
        guard count > 1 else {
            return UIImage(data: data)
        }

        // Cap extremely long animations to avoid excessive RAM usage on phones.
        let maxFrames = min(count, 90)
        let step = max(1, count / maxFrames)

        var frames: [UIImage] = []
        var totalDuration: TimeInterval = 0
        var idx = 0
        while idx < count {
            if let cgImage = CGImageSourceCreateImageAtIndex(source, idx, nil) {
                frames.append(UIImage(cgImage: cgImage))
                totalDuration += frameDuration(source: source, index: idx) * Double(step)
            }
            idx += step
        }

        guard !frames.isEmpty else { return UIImage(data: data) }
        if frames.count == 1 { return frames[0] }
        let safeDuration = max(totalDuration, Double(frames.count) * 0.04)
        return UIImage.animatedImage(with: frames, duration: safeDuration)
    }

    private static func frameDuration(source: CGImageSource, index: Int) -> TimeInterval {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] else {
            return 0.08
        }
        if let gif = properties[kCGImagePropertyGIFDictionary] as? [CFString: Any] {
            if let delay = gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double, delay > 0.01 { return delay }
            if let delay = gif[kCGImagePropertyGIFDelayTime] as? Double, delay > 0.01 { return delay }
        }
        if let webp = properties[kCGImagePropertyWebPDictionary] as? [CFString: Any] {
            if let delay = webp[kCGImagePropertyWebPUnclampedDelayTime] as? Double, delay > 0.01 { return delay }
            if let delay = webp[kCGImagePropertyWebPDelayTime] as? Double, delay > 0.01 { return delay }
        }
        if let png = properties[kCGImagePropertyPNGDictionary] as? [CFString: Any] {
            if let delay = png[kCGImagePropertyAPNGUnclampedDelayTime] as? Double, delay > 0.01 { return delay }
            if let delay = png[kCGImagePropertyAPNGDelayTime] as? Double, delay > 0.01 { return delay }
        }
        return 0.08
    }
}

@MainActor
public final class RemoteImageLoader: ObservableObject {
    @Published public private(set) var image: UIImage?
    @Published public private(set) var isLoading = false

    private var currentURL: URL?
    private var task: Task<Void, Never>?

    public init() {}

    public func load(urlString: String) {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed) else {
            cancel()
            currentURL = nil
            image = nil
            return
        }
        guard currentURL != url else { return }
        cancel()
        currentURL = url

        if let cached = ImageCache.shared.image(for: url) {
            image = cached
            isLoading = false
            return
        }

        image = nil
        isLoading = true
        let connection = AlternativeConnection.shared
        let primary = connection.resolve(url)
        let mayFallBack = primary == url && connection.canFallBack(for: url)
        task = Task { [weak self] in
            var decoded = await Self.fetch(primary, timeout: mayFallBack ? 8 : 15)
            // The picture server may be blocked in this network: try its mirror and keep using
            // mirrors for the rest of the session («Альтернативное соединение»).
            if case .unreachable = decoded, mayFallBack, !Task.isCancelled {
                let mirror = connection.mirror(of: url)
                decoded = await Self.fetch(mirror, timeout: 15)
                if case .image = decoded { connection.noteMirrorWorked() }
            }
            guard !Task.isCancelled else { return }
            if case .image(let picture) = decoded {
                ImageCache.shared.insert(picture, for: url)
                self?.image = picture
            }
            self?.isLoading = false
        }
    }

    private enum FetchResult {
        case image(UIImage)
        /// No answer, a blocked-network stub, or a refusal: worth trying the mirror.
        case unreachable
        /// The server answered that there is no such picture.
        case missing
    }

    private static func fetch(_ url: URL, timeout: TimeInterval) async -> FetchResult {
        var request = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: timeout)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { return .unreachable }
            switch http.statusCode {
            case 200...299:
                if let picture = ImageCache.decodeImage(data: data) { return .image(picture) }
                return .unreachable
            case 404, 410:
                return .missing
            default:
                return .unreachable
            }
        } catch let error as URLError where error.code == .cancelled || error.code == .notConnectedToInternet {
            return .missing
        } catch {
            return .unreachable
        }
    }

    public func cancel() {
        task?.cancel()
        task = nil
        isLoading = false
    }

    deinit {
        task?.cancel()
    }
}
