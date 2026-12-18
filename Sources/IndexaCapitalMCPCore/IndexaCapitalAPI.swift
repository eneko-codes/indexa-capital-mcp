import Foundation

public protocol TokenSource: Sendable {
    func token() async throws(ToolError) -> String
}

public struct HTTPResponse: Sendable {
    public var status: Int
    public var body: Result<Data, ReadFailure>

    public struct ReadFailure: Error, Sendable {
        public init() {}
    }

    public init(status: Int, body: Result<Data, ReadFailure>) {
        self.status = status
        self.body = body
    }
}

public protocol HTTPTransport: Sendable {
    func get(_ request: URLRequest, byteLimit: Int) async throws -> HTTPResponse
}

public struct IndexaCapitalAPI: Sendable {

    static let baseURL = "https://api.indexacapital.com"

    static let maximumBodyBytes = 1 << 20

    private let token: any TokenSource
    private let transport: any HTTPTransport

    public init(token: any TokenSource, transport: any HTTPTransport) {
        self.token = token
        self.transport = transport
    }

    func get(_ path: String, byteLimit: Int) async throws(ToolError) -> String {
        let secret = try await token.token()
        guard let url = URL(string: Self.baseURL + path) else { throw .internalRequest }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(secret, forHTTPHeaderField: "X-AUTH-TOKEN")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let response: HTTPResponse
        do {
            response = try await transport.get(request, byteLimit: byteLimit)
        } catch {
            throw .network
        }
        guard response.status == 200 else { throw .httpStatus(response.status, path: path) }
        guard case .success(let body) = response.body else { throw .unreadableBody(path: path) }
        guard body.count <= byteLimit else {
            throw .tooLarge(path: path, limit: byteLimit)
        }
        return String(decoding: body, as: UTF8.self)
    }
}
