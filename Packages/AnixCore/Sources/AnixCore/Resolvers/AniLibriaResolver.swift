import Foundation

public struct AniLibriaResolver: Sendable {
    private static let supportedKeywords = ["anilibria", "aniliberty", "libria.fun"]
    private static let apiBase = "https://aniliberty.top/api/v1/anime/releases"

    private let transport: HTTPTransport

    public init(transport: HTTPTransport = URLSessionHTTPTransport()) {
        self.transport = transport
    }

    public static func canHandle(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return supportedKeywords.contains { host.contains($0) }
    }

    public func resolve(url: URL) async throws -> ResolvedPlayback {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw AnixError.invalidURL(url.absoluteString)
        }
        let items = components.queryItems ?? []
        guard let id = items.first(where: { $0.name == "id" })?.value,
              let epRaw = items.first(where: { $0.name == "ep" })?.value,
              let episodeNumber = Int(epRaw),
              episodeNumber >= 1 else {
            throw AnixError.resolverError("Не удалось определить id или номер серии AniLibria")
        }

        guard let endpoint = URL(string: "\(Self.apiBase)/\(id)") else {
            throw AnixError.invalidURL("\(Self.apiBase)/\(id)")
        }

        let response = try await transport.send(HTTPRequest(
            url: endpoint,
            method: "GET",
            headers: [
                "User-Agent": RefererPolicy.browserUserAgent,
                "Accept": "application/json",
            ]
        ))
        guard (200...299).contains(response.statusCode) else {
            throw AnixError.httpError(statusCode: response.statusCode, message: "AniLibria API")
        }

        guard let root = try JSONSerialization.jsonObject(with: response.body) as? [String: Any],
              let episodes = root["episodes"] as? [[String: Any]],
              let target = episodes.first(where: { ($0["ordinal"] as? Int) == episodeNumber }) else {
            throw AnixError.resolverError("Серия \(episodeNumber) не найдена в AniLibria")
        }

        var streams: [ResolvedStream] = []
        for quality in [1080, 720, 480] {
            let key = "hls_\(quality)"
            guard let raw = target[key] as? String else { continue }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  let streamURL = URL(string: trimmed, relativeTo: response.url)?.absoluteURL else {
                continue
            }
            streams.append(ResolvedStream(
                url: streamURL,
                quality: StreamQuality(height: quality),
                mimeType: "application/vnd.apple.mpegurl",
                isHLS: true,
                headers: RefererPolicy.headers(for: streamURL, fallbackReferer: "https://anilibria.top/")
            ))
        }

        guard !streams.isEmpty else {
            throw AnixError.resolverError("В AniLibria нет HLS-ссылок для серии \(episodeNumber)")
        }

        let opening = parseRange(target["opening"] as? [String: Any])
        let ending = parseRange(target["ending"] as? [String: Any])
        let skipMarks = (opening != nil || ending != nil) ? SkipMarks(opening: opening, ending: ending) : nil

        return ResolvedPlayback(streams: streams, skipMarks: skipMarks, resolverName: "AniLibria")
    }

    private func parseRange(_ dict: [String: Any]?) -> SkipRange? {
        guard let dict,
              let start = (dict["start"] as? NSNumber)?.doubleValue,
              let stop = (dict["stop"] as? NSNumber)?.doubleValue,
              stop > start else {
            return nil
        }
        return SkipRange(start: start, end: stop)
    }
}
