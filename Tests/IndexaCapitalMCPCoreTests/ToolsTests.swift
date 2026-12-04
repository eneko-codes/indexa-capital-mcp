import Foundation
import Testing

@testable import IndexaCapitalMCPCore

/// Every tool against an invented token and an invented API.
@Suite("Tools")
struct ToolsTests {

    private static let invalidAccount =
        "invalid account code: expected \(AccountCode.lengths.lowerBound) to \(AccountCode.lengths.upperBound) characters from A-Z and 0-9; the codes come from indexa_capital_get_user"

    private func call(
        _ name: String, _ arguments: [String: Value]? = nil, token: FakeTokenSource = FakeTokenSource(),
        transport: FakeTransport = FakeTransport(body: #"{"invented":true}"#)
    ) async -> ToolOutput {
        let tools = IndexaCapitalTools(api: IndexaCapitalAPI(token: token, transport: transport))
        return await tools.handle(ToolCall(name: name, arguments: arguments))
    }

    @Test("indexa_capital_get_user is a GET of /users/me carrying the token, and passes the body through")
    func user() async throws {
        let transport = FakeTransport(body: #"{"accounts":[{"account_number":"ABCD1234"}]}"#)
        let output = await call(ToolCatalog.userName, [:], transport: transport)
        #expect(output == ToolOutput(text: #"{"accounts":[{"account_number":"ABCD1234"}]}"#, isError: false))

        let sent = try #require(transport.requests.first)
        #expect(transport.requests.count == 1)
        #expect(sent.request.httpMethod == "GET")
        #expect(sent.request.url?.absoluteString == "https://api.indexacapital.com/users/me")
        #expect(sent.request.value(forHTTPHeaderField: "X-AUTH-TOKEN") == FakeTokenSource.invented)
        #expect(sent.request.value(forHTTPHeaderField: "Accept") == "application/json")
        #expect(sent.request.httpBody == nil)
        #expect(sent.byteLimit == IndexaCapitalAPI.maximumBodyBytes)
    }

    @Test(
        "Each account tool fetches its own path",
        arguments: [
            (ToolCatalog.accountName, "/accounts/ABCD1234"),
            (ToolCatalog.portfolioName, "/accounts/ABCD1234/portfolio"),
            (ToolCatalog.performanceName, "/accounts/ABCD1234/performance"),
        ])
    func accountPaths(tool: String, path: String) async {
        let transport = FakeTransport(body: "{}")
        let output = await call(tool, ["account": "ABCD1234"], transport: transport)
        #expect(!output.isError)
        #expect(transport.requests.map { $0.request.url?.absoluteString } == ["https://api.indexacapital.com" + path])
    }

    @Test(
        "indexa_capital_get_account and indexa_capital_get_portfolio pass the body through unmodified",
        arguments: [ToolCatalog.accountName, ToolCatalog.portfolioName])
    func passthrough(tool: String) async {
        let body = #"{"account_number":"ABCD1234","status":"active","value":10000.0}"#
        let output = await call(tool, ["account": "ABCD1234"], transport: FakeTransport(body: body))
        #expect(output == ToolOutput(text: body, isError: false))
    }

    @Test("A lowercase or padded code is normalised before it reaches the path")
    func normalisesCode() async {
        let transport = FakeTransport(body: "{}")
        _ = await call(ToolCatalog.accountName, ["account": "  abcd1234\n"], transport: transport)
        #expect(transport.requests.first?.request.url?.path == "/accounts/ABCD1234")
    }

    @Test("An argument outside the schema is refused with the ones allowed, before any request")
    func extraArguments() async {
        let token = FakeTokenSource()
        let transport = FakeTransport(body: "{}")
        let output = await call(
            ToolCatalog.accountName, ["account": "ABCD1234", "limit": 5], token: token, transport: transport)
        #expect(
            output
                == ToolOutput(
                    text: "Not an argument of this tool: 'limit'. This tool takes: account.", isError: true))
        #expect(token.reads == 0)
        #expect(transport.requests.isEmpty)

        let none = await call(ToolCatalog.userName, ["account": "ABCD1234"], token: token, transport: transport)
        #expect(
            none
                == ToolOutput(
                    text: "Not an argument of this tool: 'account'. This tool takes no arguments.", isError: true))
    }

    @Test("A long list of unknown arguments names three and counts the rest, each clipped")
    func manyUnknownArguments() async {
        let long = String(repeating: "n", count: 200)
        let output = await call(
            ToolCatalog.userName, ["a": 1, "b": 1, "c": 1, "d": 1, "e": 1, long: 1])
        #expect(output.isError)
        #expect(output.text.contains("'a', 'b', 'c' and 3 more."))
        #expect(output.text.utf16.count < 200)
        let clipped = await call(ToolCatalog.userName, [long: 1])
        #expect(clipped.text.contains("'" + String(repeating: "n", count: ToolStandard.echoWidth) + "…'"))
    }

    private static let accountTools = [ToolCatalog.accountName, ToolCatalog.portfolioName, ToolCatalog.performanceName]

    private static let badCodes: [[String: Value]] = [
        ["account": "not-valid!"], ["account": "../../users/me"], ["account": "AB12"],
        ["account": "ABCDEFGHIJK"], ["account": "ABCD 1234"], ["account": "ABCD1234/x"],
        ["account": "ÀBCD1234"], ["account": 42], ["account": nil], [:],
    ]

    /// Each of these is refused before the token is read or a request is made.
    @Test(
        "A bad account code is refused by every account tool without touching the Keychain or the network",
        arguments: accountTools, badCodes)
    func refusesBadCodes(tool: String, arguments: [String: Value]) async {
        let token = FakeTokenSource()
        let transport = FakeTransport(body: "{}")
        let output = await call(tool, arguments, token: token, transport: transport)
        #expect(output == ToolOutput(text: Self.invalidAccount, isError: true))
        #expect(token.reads == 0)
        #expect(transport.requests.isEmpty)
    }

    @Test(
        "Every account tool accepts a code of the shortest or the longest length and refuses one outside",
        arguments: accountTools)
    func codeLengths(tool: String) async {
        for length in [AccountCode.lengths.lowerBound, AccountCode.lengths.upperBound] {
            let code = String(repeating: "A", count: length)
            let transport = FakeTransport(body: "{}")
            #expect(!(await call(tool, ["account": .string(code)], transport: transport)).isError)
            #expect(transport.requests.first?.request.url?.path.hasPrefix("/accounts/\(code)") == true)
            #expect(transport.requests.first?.request.url?.pathComponents.count == (tool == ToolCatalog.accountName ? 3 : 4))
        }
        for length in [AccountCode.lengths.lowerBound - 1, AccountCode.lengths.upperBound + 1] {
            let code = String(repeating: "A", count: length)
            #expect(
                await call(tool, ["account": .string(code)])
                    == ToolOutput(text: Self.invalidAccount, isError: true))
        }
    }

    @Test("No arguments at all is a missing code")
    func noArguments() async {
        #expect(await call(ToolCatalog.portfolioName, nil) == ToolOutput(text: Self.invalidAccount, isError: true))
    }

    @Test("An unknown tool name is repeated only in part")
    func longUnknownTool() async {
        let output = await call(String(repeating: "t", count: 500), [:])
        #expect(output.text == "unknown tool: " + String(repeating: "t", count: ToolStandard.echoWidth) + "…")
    }

    @Test("An unknown tool is refused without touching the Keychain or the network")
    func unknownTool() async {
        let token = FakeTokenSource()
        let transport = FakeTransport(body: "{}")
        let output = await call("nope", [:], token: token, transport: transport)
        #expect(output == ToolOutput(text: "unknown tool: nope", isError: true))
        #expect(token.reads == 0)
        #expect(transport.requests.isEmpty)
    }

    @Test(
        "A Keychain failure is reported and no request is made",
        arguments: [
            (
                ToolError.keychainUnreadable,
                #"Error: could not read the token from the Keychain (service "indexa-capital-api")"#
            ),
            (
                ToolError.keychainTimedOut,
                #"Error: timed out reading the token from the Keychain (service "indexa-capital-api"); is the Keychain locked?"#
            ),
        ])
    func keychainFailure(error: ToolError, text: String) async {
        let transport = FakeTransport(body: "{}")
        let output = await call(ToolCatalog.userName, [:], token: FakeTokenSource(failing: error), transport: transport)
        #expect(output == ToolOutput(text: text, isError: true))
        #expect(transport.requests.isEmpty)
    }

    @Test("No response at all is a network error")
    func network() async {
        let output = await call(ToolCatalog.userName, [:], transport: FakeTransport(nil))
        #expect(output == ToolOutput(text: "Error: network error reaching the Indexa Capital API", isError: true))
    }

    /// A refused redirect lands here too, which is what makes it diagnosable.
    @Test("A status other than 200 is reported with the path and never the body", arguments: [302, 401, 404, 500])
    func status(code: Int) async {
        let transport = FakeTransport(status: code, body: "invented error page")
        let output = await call(ToolCatalog.accountName, ["account": "abcd1234"], transport: transport)
        #expect(
            output == ToolOutput(
                text: "Error: the Indexa Capital API returned HTTP \(code) on /accounts/ABCD1234", isError: true))
        #expect(!output.text.contains("invented error page"))
        #expect(!output.text.contains(FakeTokenSource.invented))
    }

    @Test("The status wins over a body that could not be read")
    func statusBeforeBody() async {
        let transport = FakeTransport(HTTPResponse(status: 503, body: .failure(.init())))
        let output = await call(ToolCatalog.userName, [:], transport: transport)
        #expect(output.text == "Error: the Indexa Capital API returned HTTP 503 on /users/me")
    }

    @Test("A body that could not be read is reported")
    func unreadableBody() async {
        let transport = FakeTransport(HTTPResponse(status: 200, body: .failure(.init())))
        let output = await call(ToolCatalog.userName, [:], transport: transport)
        #expect(output == ToolOutput(text: "Error: could not read the response body from /users/me", isError: true))
    }

    @Test("A body exactly at the byte cap is read whole, then refused only as longer than one result")
    func bodyAtByteCap() async {
        let limit = IndexaCapitalAPI.maximumBodyBytes
        let atLimit = FakeTransport(HTTPResponse(status: 200, body: .success(Data(repeating: 0x20, count: limit))))
        #expect(
            await call(ToolCatalog.userName, [:], transport: atLimit).text
                .hasPrefix("Error: the response from /users/me holds \(limit) characters"))
    }

    @Test("The performance tool asks for its own, larger byte cap and the others for the general one")
    func byteCapPerEndpoint() async {
        for tool in [ToolCatalog.userName, ToolCatalog.accountName, ToolCatalog.portfolioName, ToolCatalog.performanceName] {
            let transport = FakeTransport(body: "{}")
            _ = await call(tool, tool == ToolCatalog.userName ? [:] : ["account": "ABCD1234"], transport: transport)
            let expected =
                tool == ToolCatalog.performanceName
                ? PerformanceResponse.maximumBodyBytes : IndexaCapitalAPI.maximumBodyBytes
            #expect(transport.requests.map(\.byteLimit) == [expected], "\(tool)")
        }
    }

    @Test("The token is read again on every call")
    func tokenPerCall() async {
        let token = FakeTokenSource()
        let tools = IndexaCapitalTools(api: IndexaCapitalAPI(token: token, transport: FakeTransport(body: "{}")))
        _ = await tools.handle(ToolCall(name: ToolCatalog.userName))
        _ = await tools.handle(ToolCall(name: ToolCatalog.userName))
        #expect(token.reads == 2)
    }
}
