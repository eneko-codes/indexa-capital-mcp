import Foundation

public struct URLSessionTransport: HTTPTransport {
    private let session: URLSession

    public static let defaultTimeout: TimeInterval = 20

    public init(timeout: TimeInterval = URLSessionTransport.defaultTimeout) {
        self.init(timeout: timeout, protocolClasses: nil)
    }

    init(timeout: TimeInterval, protocolClasses: [AnyClass]?) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        if let protocolClasses { configuration.protocolClasses = protocolClasses }
        session = URLSession(configuration: configuration, delegate: RefuseRedirects(), delegateQueue: nil)
    }

    public func get(_ request: URLRequest, byteLimit: Int) async throws -> HTTPResponse {
        let (bytes, response) = try await session.bytes(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        var body = Data()
        do {
            for try await byte in bytes {
                body.append(byte)
                if body.count > byteLimit {
                    bytes.task.cancel()
                    break
                }
            }
        } catch {
            return HTTPResponse(status: status, body: .failure(.init()))
        }
        return HTTPResponse(status: status, body: .success(body))
    }
}

final class RefuseRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        nil
    }
}
