import Foundation

public enum IndexaCapitalMCPServer {

    public static let name = "indexa-capital-mcp"
    public static let version = "1.0.0"

    public static let instructions = """
        Read-only access to Indexa Capital investment accounts: every tool is a fixed GET request, and nothing \
        here can move money, make a contribution or change an account.

        indexa_capital_status says whether a token is stored, without any request. indexa_capital_get_user lists \
        the accounts with their codes, and the other tools take one of those codes. Each result starts with a \
        line naming the account beside its code, then the API's own JSON unmodified; the performance result also \
        says what it left out and which arguments return it.
        """

    public static func run(
        token: any TokenSource = KeychainTokenSource(),
        transport: any HTTPTransport = URLSessionTransport()
    ) async {
        Diagnostics.started(version: version)
        await serveStandardStreams(
            handler: handler(
                tools: IndexaCapitalTools(api: IndexaCapitalAPI(token: token, transport: transport)),
                log: CallLog(server: name).append))
    }

    public static func handler(tools: IndexaCapitalTools, log: @escaping @Sendable (String) -> Void) -> MCPHandler {
        MCPHandler(
            name: name, version: version, instructions: instructions,
            catalog: ToolCatalog.all(), tools: tools, log: log)
    }
}
