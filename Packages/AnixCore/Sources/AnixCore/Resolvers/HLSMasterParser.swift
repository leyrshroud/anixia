import Foundation

public enum HLSMasterParser {
    public static func parse(content: String, playlistURL: URL) throws -> [ResolvedStream] {
        let lines = content
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

        guard let first = lines.first, first.hasPrefix("#EXTM3U") else {
            throw AnixError.resolverError("Ответ не является HLS-плейлистом")
        }

        let resRegex = try NSRegularExpression(pattern: #"RESOLUTION=(\d+)x(\d+)"#, options: [])
        var pendingHeight: Int? = nil
        var awaitingURI = false
        var streams: [ResolvedStream] = []
        var seen = Set<String>()

        for line in lines.dropFirst() where !line.isEmpty {
            if line.hasPrefix("#EXT-X-STREAM-INF:") {
                awaitingURI = true
                pendingHeight = nil
                let nsRange = NSRange(line.startIndex..., in: line)
                if let match = resRegex.firstMatch(in: line, range: nsRange),
                   let heightRange = Range(match.range(at: 2), in: line),
                   let height = Int(line[heightRange]), height > 0 {
                    pendingHeight = height
                }
                continue
            }
            if line.hasPrefix("#EXT") {
                awaitingURI = false
                pendingHeight = nil
                continue
            }
            if line.hasPrefix("#") { continue }
            guard awaitingURI else { continue }
            awaitingURI = false

            guard let resolved = URL(string: line, relativeTo: playlistURL)?.absoluteURL,
                  let scheme = resolved.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else {
                continue
            }
            if seen.insert(resolved.absoluteString).inserted {
                streams.append(ResolvedStream(
                    url: resolved,
                    quality: StreamQuality(height: pendingHeight),
                    mimeType: "application/vnd.apple.mpegurl",
                    isHLS: true,
                    headers: RefererPolicy.headers(for: resolved)
                ))
            }
            pendingHeight = nil
        }

        return streams.sorted { $0.quality > $1.quality }
    }
}
