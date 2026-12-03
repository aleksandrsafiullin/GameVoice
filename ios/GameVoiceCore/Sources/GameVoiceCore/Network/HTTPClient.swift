import Foundation

// MARK: - Injectable HTTP client protocol
// Real implementation wraps URLSession. Tests inject a fake.

public struct HTTPRequest {
    public var url: URL
    public var method: String
    public var headers: [String: String]
    public var body: Data?

    public init(url: URL, method: String = "POST", headers: [String: String] = [:], body: Data? = nil) {
        self.url = url
        self.method = method
        self.headers = headers
        self.body = body
    }
}

public struct HTTPResponse {
    public let statusCode: Int
    public let data: Data
    public let headers: [String: String]

    public init(statusCode: Int, data: Data, headers: [String: String] = [:]) {
        self.statusCode = statusCode
        self.data = data
        self.headers = headers
    }
}

public enum HTTPError: Error, Equatable {
    case networkError(String)
    case httpStatus(Int, String)
    case decodingError(String)
}

public protocol HTTPClient: AnyObject, Sendable {
    func send(_ request: HTTPRequest) async throws -> HTTPResponse
}

// MARK: - URLSession-backed implementation (available on all Apple platforms)

#if !os(Linux)
public final class URLSessionHTTPClient: HTTPClient {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        var urlRequest = URLRequest(url: request.url)
        urlRequest.httpMethod = request.method
        urlRequest.httpBody = request.body
        for (key, value) in request.headers {
            urlRequest.setValue(value, forHTTPHeaderField: key)
        }
        let (data, response) = try await session.data(for: urlRequest)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw HTTPError.networkError("Not an HTTP response")
        }
        var headers: [String: String] = [:]
        for (key, value) in httpResponse.allHeaderFields {
            if let k = key as? String, let v = value as? String { headers[k] = v }
        }
        if httpResponse.statusCode >= 400 {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw HTTPError.httpStatus(httpResponse.statusCode, body)
        }
        return HTTPResponse(statusCode: httpResponse.statusCode, data: data, headers: headers)
    }
}
#endif
