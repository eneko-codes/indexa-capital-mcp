import Foundation
import Synchronization

@testable import IndexaCapitalMCPCore

final class FakeTokenSource: TokenSource {
    static let invented = "NOT-A-REAL-TOKEN"

    private let failure: ToolError?
    private let readCount = Mutex(0)

    init(failing failure: ToolError? = nil) {
        self.failure = failure
    }

    var reads: Int { readCount.withLock { $0 } }

    func token() async throws(ToolError) -> String {
        readCount.withLock { $0 += 1 }
        if let failure { throw failure }
        return Self.invented
    }
}

final class FakeTransport: HTTPTransport {
    struct Unreachable: Error {}

    private let response: HTTPResponse?
    private let recorded = Mutex<[(request: URLRequest, byteLimit: Int)]>([])

    init(_ response: HTTPResponse?) {
        self.response = response
    }

    convenience init(status: Int = 200, body: String) {
        self.init(HTTPResponse(status: status, body: .success(Data(body.utf8))))
    }

    var requests: [(request: URLRequest, byteLimit: Int)] { recorded.withLock { $0 } }

    func get(_ request: URLRequest, byteLimit: Int) async throws -> HTTPResponse {
        recorded.withLock { $0.append((request, byteLimit)) }
        guard let response else { throw Unreachable() }
        return response
    }
}

struct Expected {
    var text: String
    var isError: Bool
}

func == (lhs: ToolOutput, rhs: Expected) -> Bool {
    guard lhs.isError == rhs.isError else { return false }
    if lhs.isError { return lhs.text == rhs.text }
    guard case .text(let last)? = lhs.content.last else { return false }
    return last == rhs.text
}

final class LogLines: Sendable {
    private let held = Mutex<[String]>([])

    var lines: [String] { held.withLock { $0 } }

    @Sendable func append(_ line: String) {
        held.withLock { $0.append(line) }
    }
}

struct FakePresence: TokenPresenceSource {
    var state: TokenPresence

    func presence() -> TokenPresence { state }
}

final class RoutedTransport: HTTPTransport {
    private let answers: [String: String]
    private let recorded = Mutex<[URLRequest]>([])

    init(_ answers: [String: String]) { self.answers = answers }

    var requests: [URLRequest] { recorded.withLock { $0 } }

    func get(_ request: URLRequest, byteLimit: Int) async throws -> HTTPResponse {
        recorded.withLock { $0.append(request) }
        let path = request.url?.path ?? ""
        guard let body = answers[path] else { return HTTPResponse(status: 404, body: .success(Data())) }
        return HTTPResponse(status: 200, body: .success(Data(body.utf8)))
    }
}

enum AccountNamingHeading {
    static let noAccounts = "No account is listed.".utf16.count
}
