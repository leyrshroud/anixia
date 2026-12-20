import Foundation

public struct VideoResolverRouter: Sendable {
    private let transport: HTTPTransport
    private let kodik: KodikResolver
    private let aniLibria: AniLibriaResolver
    private let sibnet: SibnetResolver

    public init(transport: HTTPTransport = URLSessionHTTPTransport()) {
        self.transport = transport
        self.kodik = KodikResolver(transport: transport)
        self.aniLibria = AniLibriaResolver(transport: transport)
        self.sibnet = SibnetResolver(transport: transport)
    }

    public func resolve(rawURL: String) async throws -> ResolvedPlayback {
        let normalized = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else {
            throw AnixError.resolverError("Пустая ссылка на серию")
        }
        let withScheme = normalized.hasPrefix("//") ? "https:\(normalized)" : normalized
        guard let url = URL(string: withScheme) else {
            throw AnixError.invalidURL(rawURL)
        }

        if KodikResolver.canHandle(url) {
            return try await kodik.resolve(url: url)
        }
        if AniLibriaResolver.canHandle(url) {
            return try await aniLibria.resolve(url: url)
        }
        if SibnetResolver.canHandle(url) {
            return try await sibnet.resolve(url: url)
        }

        let lower = url.absoluteString.lowercased()
        if lower.contains(".m3u8") {
            let headers = RefererPolicy.headers(for: url)
            if let response = try? await transport.send(HTTPRequest(url: url, method: "GET", headers: headers)),
               (200...299).contains(response.statusCode),
               let content = String(data: response.body, encoding: .utf8),
               let variants = try? HLSMasterParser.parse(content: content, playlistURL: url),
               !variants.isEmpty {
                return ResolvedPlayback(streams: variants, resolverName: "HLS")
            }
            return ResolvedPlayback(
                streams: [ResolvedStream(
                    url: url,
                    quality: StreamQuality(height: nil),
                    mimeType: "application/vnd.apple.mpegurl",
                    isHLS: true,
                    headers: headers
                )],
                resolverName: "HLS"
            )
        }

        if lower.contains(".mp4") || lower.contains(".mov") {
            return ResolvedPlayback(
                streams: [ResolvedStream(
                    url: url,
                    quality: StreamQuality(height: nil, label: "MP4"),
                    mimeType: "video/mp4",
                    isHLS: false,
                    headers: RefererPolicy.headers(for: url)
                )],
                resolverName: "Direct"
            )
        }

        throw AnixError.resolverError("Источник видео пока не поддерживается: \(url.host ?? rawURL)")
    }
}
