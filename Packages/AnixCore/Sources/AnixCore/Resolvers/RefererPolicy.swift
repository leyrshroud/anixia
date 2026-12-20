import Foundation

public enum RefererPolicy {
    public static let browserUserAgent =
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36"

    private static let hostRules: [(suffix: String, referer: String)] = [
        ("kodikplayer.com", "https://kodikplayer.com/"),
        ("kodik-cdn.com", "https://kodikplayer.com/"),
        ("kodik-storage.com", "https://kodikplayer.com/"),
        ("solodcdn.com", "https://kodikplayer.com/"),
        ("zerocdn.com", "https://kodikplayer.com/"),
        ("animedia.tv", "https://kodikplayer.com/"),
        ("aniqit.com", "https://kodikplayer.com/"),
        ("aniqart.com", "https://kodikplayer.com/"),
        ("anixis.com", "https://kodikplayer.com/"),
        ("sibnet.ru", "https://video.sibnet.ru/"),
        ("vkuservideo.net", "https://vk.com/"),
        ("userapi.com", "https://ok.ru/"),
        ("studiomir.club", "https://api.studiomir.club/"),
        ("rutube.ru", "https://rutube.ru/"),
        ("rutubelist.ru", "https://rutube.ru/"),
        ("mail.ru", "https://my.mail.ru/"),
        ("imgsmail.ru", "https://my.mail.ru/"),
        ("myvi.tv", "https://www.myvi.top/"),
        ("csst.online", "https://secvideo1.online/"),
        ("sstrge.online", "https://secvideo1.online/"),
        ("sovetromantica.com", "https://sovetromantica.com/"),
        ("anilibria.top", "https://anilibria.top/"),
        ("anilibria.tv", "https://anilibria.top/"),
        ("aniliberty.top", "https://anilibria.top/"),
        ("libria.fun", "https://anilibria.top/"),
        ("collaps.io", "https://collaps.io/"),
    ]

    public static func referer(for url: URL) -> String? {
        guard let host = url.host?.lowercased() else { return nil }
        for rule in hostRules {
            if host == rule.suffix || host.hasSuffix(".\(rule.suffix)") {
                return rule.referer
            }
        }
        return nil
    }

    public static func headers(for url: URL, fallbackReferer: String? = nil) -> [String: String] {
        var headers: [String: String] = [
            "User-Agent": browserUserAgent,
        ]
        if let ref = referer(for: url) ?? fallbackReferer {
            headers["Referer"] = ref
        }
        return headers
    }
}
