import Foundation
import Testing

@testable import IndexaCapitalMCPCore

@Suite("Catalogue")
struct CatalogueTests {

    private let handler = IndexaCapitalMCPServer.handler(
        tools: IndexaCapitalTools(
            api: IndexaCapitalAPI(token: FakeTokenSource(), transport: FakeTransport(body: "{}")),
            presence: FakePresence(state: .configured)),
        log: LogLines().append)

    private func result(_ request: String) async throws -> [String: Value] {
        let line = try #require(await handler.respond(to: request))
        let message = try JSONDecoder().decode(Value.self, from: Data(line.utf8))
        return try #require(message.objectValue?["result"]?.objectValue)
    }

    private static let accountSchema: Value = [
        "type": "object",
        "properties": [
            "account": [
                "type": "string",
                "description":
                    "Indexa Capital account code (for example ABCD1234), as indexa_capital_get_user lists it. \(AccountCode.lengths.lowerBound) to \(AccountCode.lengths.upperBound) characters from A-Z and 0-9; lowercase is accepted",
            ]
        ],
        "required": ["account"],
        "additionalProperties": false,
    ]

    private static let performanceSchema: Value = [
        "type": "object",
        "properties": [
            "account": [
                "type": "string",
                "description":
                    "Indexa Capital account code (for example ABCD1234), as indexa_capital_get_user lists it. \(AccountCode.lengths.lowerBound) to \(AccountCode.lengths.upperBound) characters from A-Z and 0-9; lowercase is accepted",
            ],
            "from_date": [
                "type": "string",
                "description":
                    "First day of daily data to include, as YYYY-MM-DD, inclusive. Without from_date and to_date, no daily data is returned. With to_date alone, the range starts at the first day there is",
            ],
            "to_date": [
                "type": "string",
                "description":
                    "Last day of daily data to include, as YYYY-MM-DD, inclusive. With from_date alone, the range ends at the last day there is. A range may hold at most \(PerformanceResponse.maximumDays) days",
            ],
            "projection": [
                "type": "boolean",
                "description":
                    "Include the monthly projection of expected, best and worst outcomes. Left out by default",
            ],
        ],
        "required": ["account"],
        "additionalProperties": false,
    ]

    private static let annotations: Value = [
        "readOnlyHint": true, "destructiveHint": false, "idempotentHint": true, "openWorldHint": true,
    ]

    private static let localAnnotations: Value = [
        "readOnlyHint": true, "destructiveHint": false, "idempotentHint": true, "openWorldHint": false,
    ]

    private static let noArguments: Value = [
        "type": "object", "properties": [:], "required": [], "additionalProperties": false,
    ]

    @Test("tools/list advertises the five tools exactly, sorted by name, each with its effect and kind of object")
    func listIsPinned() async throws {
        let listed = try #require(try await result(#"{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{}}}}"#)["tools"]?.arrayValue)
        let expected: [(name: String, title: String, tool: Tool, schema: Value, annotations: Value, kind: String)] = [
            ("indexa_capital_get_account", "Indexa Capital account details", ToolCatalog.account, Self.accountSchema, Self.annotations, "account"),
            ("indexa_capital_get_performance", "Indexa Capital performance", ToolCatalog.performance, Self.performanceSchema, Self.annotations, "account performance"),
            ("indexa_capital_get_portfolio", "Indexa Capital portfolio", ToolCatalog.portfolio, Self.accountSchema, Self.annotations, "account portfolio"),
            ("indexa_capital_status", "Indexa Capital token status", ToolCatalog.status, Self.noArguments, Self.localAnnotations, "token"),
            ("indexa_capital_get_user", "Indexa Capital user and accounts", ToolCatalog.user, Self.noArguments, Self.annotations, "user"),
        ]
        #expect(listed.count == expected.count)
        for (entry, wanted) in zip(listed, expected) {
            let fields = try #require(entry.objectValue)
            #expect(fields["name"] == .string(wanted.name))
            #expect(fields["title"] == .string(wanted.title))
            #expect(fields["description"] == .string(wanted.tool.description ?? ""))
            #expect(fields["inputSchema"] == wanted.schema, "\(wanted.name)")
            #expect(fields["annotations"] == wanted.annotations, "\(wanted.name)")
            let meta = fields["_meta"]?.objectValue
            #expect(meta?["codes.eneko.mcp/effect"] == "read")
            #expect(meta?["codes.eneko.mcp/object"] == .string(wanted.kind))
        }
    }

    @Test("server/discover names the server and states the workflow and the read-only rule")
    func discover() async throws {
        let answer = try await result(
            #"{"jsonrpc":"2.0","id":1,"method":"server/discover","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{}}}}"#)
        #expect(answer["_meta"]?.objectValue?["io.modelcontextprotocol/serverInfo"] == ["name": "indexa-capital-mcp", "version": .string(IndexaCapitalMCPServer.version)])
        let instructions = try #require(answer["instructions"]?.stringValue).lowercased()
        #expect(instructions.contains("indexa_capital_get_user"))
        #expect(instructions.contains("read-only"))
        #expect(instructions.contains("indexa_capital_status"))
    }

    @Test("Every advertised tool is reachable through dispatch")
    func everyToolDispatches() {
        for tool in ToolCatalog.all() {
            #expect(ToolCatalog.endpoint(named: tool.name) != nil, "\(tool.name) has no endpoint")
        }
    }

    @Test("Every path is a fixed template with the code as its only variable")
    func paths() {
        #expect(ToolCatalog.Endpoint.user.path(account: "IGNORED1") == "/users/me")
        #expect(ToolCatalog.Endpoint.account.path(account: "ABCD1234") == "/accounts/ABCD1234")
        #expect(ToolCatalog.Endpoint.portfolio.path(account: "ABCD1234") == "/accounts/ABCD1234/portfolio")
        #expect(ToolCatalog.Endpoint.performance.path(account: "ABCD1234") == "/accounts/ABCD1234/performance")
        #expect(!ToolCatalog.Endpoint.user.needsAccount)
        #expect(!ToolCatalog.Endpoint.status.needsAccount)
        #expect(ToolCatalog.Endpoint.status.path(account: "") == "")
    }
}
