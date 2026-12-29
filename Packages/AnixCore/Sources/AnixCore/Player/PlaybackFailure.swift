import Foundation

/// Why an episode does not play, in words that tell the viewer what to do.
public enum PlaybackFailure: Equatable, Sendable {
    case offline
    case noConnection
    case serverNotResponding
    case wrongDate
    case unavailable
    case damaged
    case unknown

    public var title: String {
        switch self {
        case .offline: return "Нет подключения к интернету"
        case .noConnection: return "Нет соединения с сервером видео"
        case .serverNotResponding: return "Сервер с видео не отвечает"
        case .wrongDate: return "Проверьте дату и время"
        case .unavailable: return "Серия недоступна"
        case .damaged: return "Видео повреждено"
        case .unknown: return "Не удалось открыть серию"
        }
    }

    public var hint: String {
        switch self {
        case .offline: return "Проверьте Wi-Fi или мобильную сеть"
        case .noConnection: return "Попробуйте другую сеть или VPN"
        case .serverNotResponding: return "Попробуйте позже или выберите другую озвучку"
        case .wrongDate: return "Если они неверны, видео не загрузится"
        case .unavailable, .damaged: return "Попробуйте другую озвучку или источник"
        case .unknown: return "Попробуйте ещё раз или выберите другую озвучку"
        }
    }

    /// Worth asking for the links once more before showing the error.
    public var isTransient: Bool {
        switch self {
        case .noConnection, .serverNotResponding, .unknown: return true
        case .offline, .wrongDate, .unavailable, .damaged: return false
        }
    }

    /// Fresh links or a lower quality may help an already opened video.
    public var isRecoverable: Bool {
        self != .offline && self != .wrongDate
    }

    public init(_ error: Error?) {
        guard let error else {
            self = .unknown
            return
        }
        if let error = error as? AnixError {
            switch error {
            case .networkError(_, let code):
                self = code.flatMap(Self.init(urlErrorCode:)) ?? .noConnection
            case .httpError(let status, _):
                self = Self(httpStatus: status)
            case .resolverError, .invalidURL, .unauthorized, .apiError:
                self = .unavailable
            case .decodingError:
                self = .unknown
            }
            return
        }
        // AVPlayer wraps the real reason, sometimes several times.
        var chain: [NSError] = []
        var next: NSError? = error as NSError
        while let current = next, chain.count < 6 {
            chain.append(current)
            next = current.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        self = chain.reversed().lazy.compactMap(Self.init(systemError:)).first ?? .unknown
    }

    private init(httpStatus: Int) {
        switch httpStatus {
        case 408, 429, 500...599: self = .serverNotResponding
        default: self = .unavailable
        }
    }

    private init?(systemError: NSError) {
        switch systemError.domain {
        case NSURLErrorDomain:
            self.init(urlErrorCode: systemError.code)
        case "CoreMediaErrorDomain":
            switch systemError.code {
            case -12660, -12938: self = .unavailable // HTTP 403 and 404
            case -12661, -12889: self = .serverNotResponding // HTTP 503, no answer for a playlist
            default: return nil
            }
        case "AVFoundationErrorDomain":
            switch systemError.code {
            case -11821, -11828, -11829: self = .damaged // decoding, unknown format, parsing
            case -11835, -11863: self = .unavailable // not authorized, unavailable
            default: return nil
            }
        default:
            return nil
        }
    }

    private init?(urlErrorCode: Int) {
        switch urlErrorCode {
        case -1009, -1018, -1020: self = .offline
        case -1003, -1004, -1005, -1006, -1200: self = .noConnection
        case -1001: self = .serverNotResponding
        case -1201, -1202, -1203, -1204: self = .wrongDate
        case -1100, -1102: self = .unavailable
        case -1011, -1008: self = .serverNotResponding
        default: return nil
        }
    }
}
