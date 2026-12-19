import Foundation
import Testing

@testable import IndexaCapitalMCPCore

@Suite("indexa_capital_status")
struct StatusTests {

    private func status(
        _ state: TokenPresence, token: FakeTokenSource = FakeTokenSource(), transport: FakeTransport = FakeTransport(body: "{}"),
        arguments: [String: Value] = [:]
    ) async -> ToolOutput {
        let tools = IndexaCapitalTools(
            api: IndexaCapitalAPI(token: token, transport: transport), presence: FakePresence(state: state))
        return await tools.handle(ToolCall(name: ToolCatalog.statusName, arguments: arguments))
    }

    @Test("A stored token is reported as configured, with no request and no read of the token")
    func configured() async {
        let token = FakeTokenSource()
        let transport = FakeTransport(body: "{}")
        let output = await status(.configured, token: token, transport: transport)
        #expect(!output.isError)
        #expect(output.objects.isEmpty)
        #expect(output.text.contains("token: configured: the item exists, and only a call to the API shows whether the token is accepted"))
        #expect(output.text.contains("server: indexa-capital-mcp \(IndexaCapitalMCPServer.version)"))
        #expect(output.text.contains("not contacted by this tool"))
        #expect(token.reads == 0)
        #expect(transport.requests.isEmpty)
        #expect(!output.text.contains(FakeTokenSource.invented))
    }

    @Test("A missing token is reported with the command that stores it through a secure prompt")
    func missing() async {
        let output = await status(.missing)
        #expect(!output.isError)
        #expect(output.text.contains("token: not configured. Store it with: security add-generic-password -s indexa-capital-api"))
        #expect(output.text.contains("-U -w"))
    }

    @Test("A Keychain that cannot be asked without a dialog is reported as undetermined")
    func undetermined() async {
        let output = await status(.undetermined)
        #expect(output.text.contains("token: could not be determined without a Keychain dialog"))
    }

    @Test("An argument is refused, because the tool takes none")
    func refusesArguments() async {
        let output = await status(.configured, arguments: ["account": "ABCD1234"])
        #expect(output.isError)
        #expect(output.text == "Not an argument of this tool: 'account'. This tool takes no arguments.")
    }

    @Test("The real lookup asks about an item that does not exist and never finds one")
    func realLookup() {
        let missing = KeychainPresence(service: "codes.eneko.indexa-capital-mcp.test-\(UUID().uuidString)", account: "nobody")
        #expect(missing.presence() != .configured)
    }
}

@Suite("Accounts are named beside their codes")
struct AccountNamesTests {

    private static let user = #"{"accounts":[{"account_number":"ABCD1234","type":"mutual","status":"active"},{"account_number":"wxyz9876","name":"Retirement","status":"active"}]}"#

    private func tools(_ transport: any HTTPTransport, log: LogLines = LogLines()) -> MCPHandler {
        IndexaCapitalMCPServer.handler(
            tools: IndexaCapitalTools(
                api: IndexaCapitalAPI(token: FakeTokenSource(), transport: transport),
                presence: FakePresence(state: .configured)),
            log: log.append)
    }

    private func call(_ handler: MCPHandler, _ name: String, _ arguments: String = "{}") async throws -> (blocks: [String], objects: Value?) {
        let reply = await handler.respond(
            to: #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{}},"name":"\#(name)","arguments":\#(arguments)}}"#)
        let line = try #require(reply)
        let result = try #require(try JSONDecoder().decode(Value.self, from: Data(line.utf8)).objectValue?["result"]?.objectValue)
        let blocks = result["content"]?.arrayValue?.compactMap { $0.objectValue?["text"]?.stringValue } ?? []
        return (blocks, nil)
    }

    @Test("The user result starts with each account beside its code, then the API's JSON unmodified")
    func userHeading() async throws {
        let output = try await call(tools(FakeTransport(body: Self.user)), ToolCatalog.userName)
        #expect(output.blocks == ["Accounts: ABCD1234 (mutual account (active)), WXYZ9876 (Retirement).", Self.user])
    }

    @Test("An account that has a name is called by it, one that has not by its type and status")
    func naming() {
        #expect(AccountNaming.name(of: ["name": "Retirement", "type": "mutual"]) == "Retirement")
        #expect(AccountNaming.name(of: ["type": "pension", "status": "active"]) == "pension account (active)")
        #expect(AccountNaming.name(of: ["type": "pension"]) == "pension account")
        #expect(AccountNaming.name(of: ["status": "closed"]) == "account (closed)")
        #expect(AccountNaming.name(of: [:]) == "account")
        #expect(AccountNaming.name(of: ["name": "  ", "type": "mutual"]) == "mutual account")
    }

    @Test("A long list of accounts names the first ones and counts the rest")
    func longList() {
        let accounts = (0..<25).map { NamedAccount(code: "ABCD\(String(format: "%04d", $0))", name: "account") }
        let heading = AccountNaming.heading(accounts)
        #expect(heading.hasSuffix("and 5 more."))
        #expect(heading.contains("ABCD0019 (account)"))
        #expect(!heading.contains("ABCD0020"))
    }

    @Test("The account result names the account from its own body")
    func accountHeading() async throws {
        let transport = RoutedTransport(["/accounts/ABCD1234": #"{"account_number":"ABCD1234","type":"mutual","status":"active"}"#])
        let output = try await call(tools(transport), ToolCatalog.accountName, #"{"account":"abcd1234"}"#)
        #expect(output.blocks.first == "Account ABCD1234 (mutual account (active)).")
        #expect(transport.requests.count == 1)
    }

    @Test("A portfolio is named by reading the account once, and by memory after that")
    func portfolioHeading() async throws {
        let transport = RoutedTransport([
            "/accounts/ABCD1234": #"{"type":"mutual","status":"active"}"#,
            "/accounts/ABCD1234/portfolio": #"{"value":123456.78}"#,
        ])
        let handler = tools(transport)
        let first = try await call(handler, ToolCatalog.portfolioName, #"{"account":"ABCD1234"}"#)
        #expect(first.blocks == ["Account ABCD1234 (mutual account (active)).", #"{"value":123456.78}"#])
        #expect(transport.requests.map { $0.url?.path } == ["/accounts/ABCD1234/portfolio", "/accounts/ABCD1234"])
        let second = try await call(handler, ToolCatalog.portfolioName, #"{"account":"ABCD1234"}"#)
        #expect(second.blocks.first == first.blocks.first)
        #expect(transport.requests.count == 3)
    }

    @Test("When the account cannot be read for its name, the portfolio still comes back")
    func nameIsBestEffort() async throws {
        let transport = RoutedTransport(["/accounts/ABCD1234/portfolio": #"{"value":1}"#])
        let output = try await call(tools(transport), ToolCatalog.portfolioName, #"{"account":"ABCD1234"}"#)
        #expect(output.blocks == ["Account ABCD1234 (account).", #"{"value":1}"#])
    }

    @Test("A long list is logged as the number of accounts it holds, and a long name is clipped")
    func countAndClip() async {
        let accounts = (0..<25).map { #"{"account_number":"ABCD\#(String(format: "%04d", $0))","name":"\#(String(repeating: "n", count: 200))"}"# }
        let body = #"{"accounts":["# + accounts.joined(separator: ",") + "]}"
        let tools = IndexaCapitalTools(
            api: IndexaCapitalAPI(token: FakeTokenSource(), transport: FakeTransport(body: body)),
            presence: FakePresence(state: .configured))
        let output = await tools.handle(ToolCall(name: ToolCatalog.userName))
        #expect(output.count == 25)
        #expect(output.objects.count == AccountNaming.mostListed)
        #expect(output.objects.allSatisfy { $0.name.count <= ToolStandard.echoWidth + 1 })
    }

    @Test("The objects of a call are the accounts, by name and code, and the log never holds an amount")
    func objectsAndLog() async throws {
        let log = LogLines()
        let transport = RoutedTransport([
            "/users/me": #"{"accounts":[{"account_number":"ABCD1234","type":"mutual","status":"active","value":987654.32}]}"#,
            "/accounts/ABCD1234/portfolio": #"{"value":987654.32,"cash":1234.5}"#,
            "/accounts/ABCD1234": #"{"type":"mutual","status":"active","value":987654.32}"#,
        ])
        let handler = tools(transport, log: log)
        _ = try await call(handler, ToolCatalog.userName)
        _ = try await call(handler, ToolCatalog.portfolioName, #"{"account":"ABCD1234"}"#)
        _ = try await call(handler, ToolCatalog.accountName, #"{"account":"BADCODE"}"#)
        #expect(log.lines.count == 3)
        for line in log.lines {
            #expect(!line.contains("987654"))
            #expect(!line.contains("1234.5"))
            #expect(!line.contains(FakeTokenSource.invented))
        }
        let first = try #require(try JSONDecoder().decode(Value.self, from: Data(log.lines[0].utf8)).objectValue)
        let named = first["objects"]?.arrayValue?.first?.objectValue
        #expect(named?["name"]?.stringValue == "mutual account (active)")
        #expect(named?["identifier"]?.stringValue == "ABCD1234")
        #expect(first["object"]?.stringValue == "user")
        #expect(first["effect"]?.stringValue == "read")
        let failed = try #require(try JSONDecoder().decode(Value.self, from: Data(log.lines[2].utf8)).objectValue)
        #expect(failed["outcome"]?.stringValue == "failed")
        #expect(failed["error"]?.stringValue == "ToolError.httpStatus")
    }

    @Test("A failure after the code is known names the account by its code")
    func failureNamesTheAccount() async {
        let tools = IndexaCapitalTools(
            api: IndexaCapitalAPI(token: FakeTokenSource(), transport: FakeTransport(status: 404, body: "")),
            presence: FakePresence(state: .configured))
        let output = await tools.handle(ToolCall(name: ToolCatalog.portfolioName, arguments: ["account": "abcd1234"]))
        #expect(output.failure == "ToolError.httpStatus")
        #expect(output.objects == [TouchedObject(name: "account", identifier: "ABCD1234")])
    }
}

@Suite("What the repository holds")
struct RepositoryContentTests {

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    @Test("The sandbox grants the network and the log folder, and nothing else")
    func entitlements() throws {
        let data = try Data(contentsOf: Self.root.appendingPathComponent("Resources/entitlements.plist"))
        let granted = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        #expect(Set(granted.keys) == [
            "com.apple.security.app-sandbox", "com.apple.security.network.client",
            "com.apple.security.temporary-exception.files.home-relative-path.read-write",
        ])
        #expect(
            granted["com.apple.security.temporary-exception.files.home-relative-path.read-write"] as? [String]
                == ["/Library/Logs/codes.eneko.mcp/"])
    }

    @Test("The token is read through the system tool the item trusts, never through this process")
    func tokenReadThroughSecurityTool() throws {
        let sources = FileManager.default.enumerator(at: Self.root.appendingPathComponent("Sources"), includingPropertiesForKeys: nil)?
            .allObjects as? [URL] ?? []
        for file in sources where file.pathExtension == "swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            if file.lastPathComponent == "TokenPresence.swift" { continue }
            #expect(!text.contains("SecItemCopyMatching"), "\(file.lastPathComponent)")
        }
        let presence = try String(contentsOf: Self.root.appendingPathComponent("Sources/IndexaCapitalMCPCore/TokenPresence.swift"), encoding: .utf8)
        #expect(presence.contains("kSecReturnAttributes"))
        #expect(!presence.contains("kSecReturnData"))
    }
}
