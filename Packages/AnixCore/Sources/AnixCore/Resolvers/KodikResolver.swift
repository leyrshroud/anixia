import Foundation

public struct KodikResolver: Sendable {
    private static let supportedSuffixes = [
        "kodik.info", "kodik.cc", "kodik.biz", "kodikplayer.com",
        "aniqit.com", "aniqart.com", "anixis.com", "animedia.tv",
    ]
    private static let defaultBase = URL(string: "https://kodikplayer.com")!
    private static let defaultEndpointPath = "/ftor"

    private let transport: HTTPTransport

    public init(transport: HTTPTransport = URLSessionHTTPTransport()) {
        self.transport = transport
    }

    public static func canHandle(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return supportedSuffixes.contains { host == $0 || host.hasSuffix(".\($0)") }
    }

    public func resolve(url rawURL: URL) async throws -> ResolvedPlayback {
        let embedURL = normalizeURL(rawURL)
        let pageResponse = try await transport.send(HTTPRequest(
            url: embedURL,
            method: "GET",
            headers: [
                "User-Agent": RefererPolicy.browserUserAgent,
                "Accept": "text/html,application/xhtml+xml,*/*;q=0.8",
            ]
        ))
        guard (200...299).contains(pageResponse.statusCode),
              let html = String(data: pageResponse.body, encoding: .utf8), !html.isEmpty else {
            throw AnixError.resolverError("Страница плеера Kodik недоступна (\(pageResponse.statusCode))")
        }

        let extracted = extractMeta(from: html, fallbackURL: pageResponse.url)
        guard let type = extracted.type, let id = extracted.id, let hash = extracted.hash else {
            throw AnixError.resolverError("Не удалось извлечь параметры видео (type/id/hash) из Kodik")
        }

        var params = extractURLParams(from: html)
        params["type"] = type
        params["id"] = id
        params["hash"] = hash

        let skipMarks = extractSkipMarks(from: html)

        // Try default /ftor first; if it fails or returns empty links, try discovering endpoint from JS bundle.
        var bodyData: Data?
        if let ftorData = try? await fetchFtor(path: Self.defaultEndpointPath, params: params, referer: pageResponse.url),
           hasValidLinks(ftorData) {
            bodyData = ftorData
        } else if let discovered = try? await discoverEndpointPath(from: html, pageURL: pageResponse.url),
                  let retryData = try? await fetchFtor(path: discovered, params: params, referer: pageResponse.url),
                  hasValidLinks(retryData) {
            bodyData = retryData
        }

        guard let finalData = bodyData else {
            throw AnixError.resolverError("Kodik не вернул ссылки на видео")
        }

        let streams = try decodeStreams(from: finalData, baseURL: pageResponse.url)
        guard !streams.isEmpty else {
            throw AnixError.resolverError("Не удалось расшифровать ссылки Kodik")
        }

        return ResolvedPlayback(streams: streams, skipMarks: skipMarks, resolverName: "Kodik")
    }

    // MARK: - Helpers

    private func normalizeURL(_ url: URL) -> URL {
        if url.scheme == nil || url.scheme?.isEmpty == true {
            return URL(string: "https:\(url.absoluteString)") ?? url
        }
        return url
    }

    private func fetchFtor(path: String, params: [String: String], referer: URL) async throws -> Data {
        guard var components = URLComponents(url: Self.defaultBase.appendingPathComponent(path), resolvingAgainstBaseURL: false) else {
            throw AnixError.invalidURL(path)
        }
        components.queryItems = params.sorted(by: { $0.key < $1.key }).map {
            URLQueryItem(name: $0.key, value: $0.value)
        }
        guard let url = components.url else {
            throw AnixError.invalidURL(path)
        }
        let response = try await transport.send(HTTPRequest(
            url: url,
            method: "GET",
            headers: [
                "User-Agent": RefererPolicy.browserUserAgent,
                "Accept": "application/json",
                "Referer": "https://kodikplayer.com/",
            ]
        ))
        guard (200...299).contains(response.statusCode) else {
            throw AnixError.httpError(statusCode: response.statusCode, message: "Kodik endpoint \(path)")
        }
        return response.body
    }

    private func hasValidLinks(_ data: Data) -> Bool {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let links = json["links"] as? [String: Any] else {
            return false
        }
        return !links.isEmpty
    }

    private func discoverEndpointPath(from html: String, pageURL: URL) async throws -> String? {
        guard let scriptPath = firstCapture(
            pattern: #"src\s*=\s*["']([^"']*/assets/js/app\.player_single\.[^"']+\.js(?:\?[^"']*)?)["']"#,
            in: html
        ), let scriptURL = URL(string: scriptPath, relativeTo: pageURL)?.absoluteURL else {
            return nil
        }
        let response = try await transport.send(HTTPRequest(
            url: scriptURL,
            method: "GET",
            headers: ["User-Agent": RefererPolicy.browserUserAgent]
        ))
        guard (200...299).contains(response.statusCode),
              let js = String(data: response.body, encoding: .utf8),
              let encoded = firstCapture(pattern: #"url\s*:\s*atob\(\s*["']([^"']+)["']\s*\)"#, in: js),
              let decodedData = Data(base64Encoded: encoded),
              let decodedPath = String(data: decodedData, encoding: .utf8),
              decodedPath.hasPrefix("/") else {
            return nil
        }
        return decodedPath
    }

    private func extractMeta(from html: String, fallbackURL: URL) -> (type: String?, id: String?, hash: String?) {
        var type = firstCapture(pattern: #"\w+\.type\s*=\s*'([^']+)'"#, in: html)
        var id = firstCapture(pattern: #"\w+\.id\s*=\s*'([^']+)'"#, in: html)
        var hash = firstCapture(pattern: #"\w+\.hash\s*=\s*'([^']+)'"#, in: html)

        if type == nil || id == nil || hash == nil {
            let parts = fallbackURL.pathComponents.filter { $0 != "/" && !$0.isEmpty }
            if parts.count >= 3 {
                type = type ?? parts[0]
                id = id ?? parts[1]
                hash = hash ?? parts[2]
            }
        }
        return (type, id, hash)
    }

    private func extractURLParams(from html: String) -> [String: String] {
        guard let rawJSON = firstCapture(pattern: #"var\s+urlParams\s*=\s*'(.*?)';"#, in: html, dotMatchesLineSeparators: true),
              let data = rawJSON.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }
        var result: [String: String] = [:]
        for (k, v) in dict {
            if let str = v as? String {
                result[k] = str
            } else if let num = v as? NSNumber {
                result[k] = num.stringValue
            }
        }
        return result
    }

    private func extractSkipMarks(from html: String) -> SkipMarks? {
        // Matches skipButton / skip_button timing blocks such as: data: "01:20-02:50" or timing: "80-170"
        let openingPattern = #"(?:opening|op)[^\n]{0,40}?(\d{1,2}:\d{2})\s*[-–]\s*(\d{1,2}:\d{2})"#
        let endingPattern = #"(?:ending|ed)[^\n]{0,40}?(\d{1,2}:\d{2})\s*[-–]\s*(\d{1,2}:\d{2})"#

        let opening = parseSkipRange(pattern: openingPattern, in: html)
            ?? parseSkipButtonData(in: html)
        let ending = parseSkipRange(pattern: endingPattern, in: html)

        if opening == nil && ending == nil {
            return nil
        }
        return SkipMarks(opening: opening, ending: ending)
    }

    private func parseSkipButtonData(in html: String) -> SkipRange? {
        guard let block = firstCapture(
            pattern: #"skip_button[^\n]{0,120}?data\s*:\s*["'](\d{1,2}:\d{2})-(\d{1,2}:\d{2})["']"#,
            in: html
        ) else {
            return nil
        }
        _ = block
        guard let regex = try? NSRegularExpression(
            pattern: #"skip_button[^\n]{0,120}?data\s*:\s*["'](\d{1,2}:\d{2})-(\d{1,2}:\d{2})["']"#,
            options: [.caseInsensitive]
        ) else {
            return nil
        }
        let nsRange = NSRange(html.startIndex..., in: html)
        guard let match = regex.firstMatch(in: html, range: nsRange),
              let r1 = Range(match.range(at: 1), in: html),
              let r2 = Range(match.range(at: 2), in: html),
              let start = parseTimestamp(String(html[r1])),
              let end = parseTimestamp(String(html[r2])),
              end > start else {
            return nil
        }
        return SkipRange(start: start, end: end)
    }

    private func parseSkipRange(pattern: String, in html: String) -> SkipRange? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let nsRange = NSRange(html.startIndex..., in: html)
        guard let match = regex.firstMatch(in: html, range: nsRange),
              let r1 = Range(match.range(at: 1), in: html),
              let r2 = Range(match.range(at: 2), in: html),
              let start = parseTimestamp(String(html[r1])),
              let end = parseTimestamp(String(html[r2])),
              end > start else {
            return nil
        }
        return SkipRange(start: start, end: end)
    }

    private func parseTimestamp(_ raw: String) -> TimeInterval? {
        let parts = raw.split(separator: ":").compactMap { Double($0) }
        if parts.count == 2 {
            return parts[0] * 60 + parts[1]
        } else if parts.count == 3 {
            return parts[0] * 3600 + parts[1] * 60 + parts[2]
        }
        return nil
    }

    private func decodeStreams(from data: Data, baseURL: URL) throws -> [ResolvedStream] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let links = root["links"] as? [String: [[String: Any]]] else {
            throw AnixError.resolverError("Некорректный формат ответа Kodik")
        }

        var streams: [ResolvedStream] = []
        for (qualityKey, items) in links {
            let height = Int(qualityKey)
            for item in items {
                guard let rawSrc = item["src"] as? String else { continue }
                let trimmed = rawSrc.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty,
                      let decodedStr = Self.decodeSourceLink(trimmed),
                      let url = resolveLinkURL(decodedStr, relativeTo: baseURL) else {
                    continue
                }
                let mimeType = item["type"] as? String
                let isHLS = url.path.lowercased().hasSuffix(".m3u8")
                    || (mimeType?.lowercased().contains("mpegurl") ?? false)
                    || url.absoluteString.lowercased().contains(".m3u8")
                streams.append(ResolvedStream(
                    url: url,
                    quality: StreamQuality(height: height),
                    mimeType: mimeType ?? (isHLS ? "application/vnd.apple.mpegurl" : "video/mp4"),
                    isHLS: isHLS,
                    headers: RefererPolicy.headers(for: url, fallbackReferer: "https://kodikplayer.com/")
                ))
            }
        }
        return streams.sorted { $0.quality > $1.quality }
    }

    private func resolveLinkURL(_ raw: String, relativeTo baseURL: URL) -> URL? {
        if raw.hasPrefix("//") {
            return URL(string: "https:\(raw)")
        }
        if raw.hasPrefix("http://") || raw.hasPrefix("https://") {
            return URL(string: raw)
        }
        return URL(string: raw, relativeTo: baseURL)?.absoluteURL
    }

    /// Decodes either a plain URL or a Caesar+Base64 obfuscated Kodik link.
    /// Tries shift 18 first (current Kodik standard), then scans all shifts 0...25.
    public static func decodeSourceLink(_ input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") || trimmed.hasPrefix("//") {
            return trimmed
        }

        let candidates = [18] + (0..<26).filter { $0 != 18 }
        for shift in candidates {
            let shifted = caesarShift(trimmed, by: shift)
            var padded = shifted
            let remainder = padded.count % 4
            if remainder != 0 {
                padded += String(repeating: "=", count: 4 - remainder)
            }
            if let data = Data(base64Encoded: padded),
               let decoded = String(data: data, encoding: .utf8),
               decoded.hasPrefix("//") || decoded.hasPrefix("http://") || decoded.hasPrefix("https://") {
                return decoded
            }
        }
        return nil
    }

    private static func caesarShift(_ input: String, by shift: Int) -> String {
        var scalars = String.UnicodeScalarView()
        scalars.reserveCapacity(input.unicodeScalars.count)
        for scalar in input.unicodeScalars {
            let v = Int(scalar.value)
            if v >= 65 && v <= 90 {
                let shifted = ((v - 65 + shift) % 26) + 65
                scalars.append(UnicodeScalar(shifted)!)
            } else if v >= 97 && v <= 122 {
                let shifted = ((v - 97 + shift) % 26) + 97
                scalars.append(UnicodeScalar(shifted)!)
            } else {
                scalars.append(scalar)
            }
        }
        return String(scalars)
    }

    private func firstCapture(pattern: String, in text: String, dotMatchesLineSeparators: Bool = false) -> String? {
        var options: NSRegularExpression.Options = [.caseInsensitive]
        if dotMatchesLineSeparators {
            options.insert(.dotMatchesLineSeparators)
        }
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else {
            return nil
        }
        let nsRange = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: nsRange),
              match.numberOfRanges > 1,
              let captureRange = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[captureRange])
    }
}
