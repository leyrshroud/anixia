import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct HTTPRequest: Sendable {
    public var url: URL
    public var method: String
    public var headers: [String: String]
    public var body: Data?
    public var timeout: TimeInterval

    public init(
        url: URL,
        method: String = "GET",
        headers: [String: String] = [:],
        body: Data? = nil,
        timeout: TimeInterval = 20
    ) {
        self.url = url
        self.method = method
        self.headers = headers
        self.body = body
        self.timeout = timeout
    }
}

public struct HTTPResponse: Sendable {
    public let statusCode: Int
    public let url: URL
    public let headers: [String: String]
    public let body: Data

    public init(statusCode: Int, url: URL, headers: [String: String] = [:], body: Data) {
        self.statusCode = statusCode
        self.url = url
        self.headers = headers
        self.body = body
    }

    public func header(_ name: String) -> String? {
        let target = name.lowercased()
        for (key, value) in headers where key.lowercased() == target {
            return value
        }
        return nil
    }
}

public protocol HTTPTransport: Sendable {
    func send(_ request: HTTPRequest) async throws -> HTTPResponse
}

public final class URLSessionHTTPTransport: HTTPTransport, @unchecked Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        // API answers are live data: never serve them from `URLCache`, or a refreshed
        // profile can come back with stale fields such as its badge.
        var urlRequest = URLRequest(
            url: request.url,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: request.timeout
        )
        urlRequest.httpMethod = request.method
        for (key, value) in request.headers {
            urlRequest.setValue(value, forHTTPHeaderField: key)
        }
        urlRequest.httpBody = request.body

        return try await withCheckedThrowingContinuation { continuation in
            let task = session.dataTask(with: urlRequest) { data, response, error in
                if let error {
                    continuation.resume(throwing: AnixError.networkError(
                        error.localizedDescription,
                        code: (error as NSError).code
                    ))
                    return
                }
                guard let httpResponse = response as? HTTPURLResponse else {
                    continuation.resume(throwing: AnixError.networkError("Некорректный ответ сервера"))
                    return
                }
                var responseHeaders: [String: String] = [:]
                for (k, v) in httpResponse.allHeaderFields {
                    if let key = k as? String {
                        responseHeaders[key] = "\(v)"
                    }
                }
                let finalURL = httpResponse.url ?? request.url
                continuation.resume(returning: HTTPResponse(
                    statusCode: httpResponse.statusCode,
                    url: finalURL,
                    headers: responseHeaders,
                    body: data ?? Data()
                ))
            }
            task.resume()
        }
    }
}
