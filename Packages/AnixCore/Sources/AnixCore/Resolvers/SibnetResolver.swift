import Foundation

public struct SibnetResolver: Sendable {
    private let transport: HTTPTransport

    public init(transport: HTTPTransport = URLSessionHTTPTransport()) {
        self.transport = transport
    }

    public static func canHandle(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "sibnet.ru" || host.hasSuffix(".sibnet.ru")
    }

    public func resolve(url: URL) async throws -> ResolvedPlayback {
        let pageResponse = try await transport.send(HTTPRequest(
            url: url,
            method: "GET",
            headers: [
                "User-Agent": RefererPolicy.browserUserAgent,
                "Accept": "text/html,application/xhtml+xml,*/*;q=0.8",
            ]
        ))
        guard (200...299).contains(pageResponse.statusCode),
              let html = String(data: pageResponse.body, encoding: .utf8) else {
            throw AnixError.resolverError("Страница Sibnet недоступна (\(pageResponse.statusCode))")
        }

        let regex = try NSRegularExpression(pattern: #"\bsrc\s*:\s*(?:"([^"]+)"|'([^']+)')"#, options: [])
        let nsRange = NSRange(html.startIndex..., in: html)
        guard let match = regex.firstMatch(in: html, range: nsRange) else {
            throw AnixError.resolverError("Не найдена ссылка на видео на странице Sibnet")
        }

        let captured: String?
        if let r1 = Range(match.range(at: 1), in: html) {
            captured = String(html[r1])
        } else if let r2 = Range(match.range(at: 2), in: html) {
            captured = String(html[r2])
        } else {
            captured = nil
        }

        guard let sourcePath = captured,
              let sourceURL = URL(string: sourcePath, relativeTo: pageResponse.url)?.absoluteURL else {
            throw AnixError.resolverError("Некорректная ссылка Sibnet")
        }

        // Follow redirect with Referer to obtain final CDN URL.
        let headers = RefererPolicy.headers(for: sourceURL, fallbackReferer: pageResponse.url.absoluteString)
        let probeResponse = try? await transport.send(HTTPRequest(
            url: sourceURL,
            method: "HEAD",
            headers: headers
        ))
        let finalURL = probeResponse?.url ?? sourceURL
        let contentType = probeResponse?.header("Content-Type")?.split(separator: ";").first.map(String.init)

        let stream = ResolvedStream(
            url: finalURL,
            quality: StreamQuality(height: nil, label: "Sibnet"),
            mimeType: contentType ?? "video/mp4",
            isHLS: finalURL.path.lowercased().hasSuffix(".m3u8"),
            headers: RefererPolicy.headers(for: finalURL, fallbackReferer: pageResponse.url.absoluteString)
        )
        return ResolvedPlayback(streams: [stream], resolverName: "Sibnet")
    }
}
