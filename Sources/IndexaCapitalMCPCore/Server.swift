import Foundation

public enum IndexaCapitalMCPServer {

    public static let name = "indexa-capital-mcp"
    public static let version = "2.0.1"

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
            name: name, version: version,
            catalog: ToolCatalog.all(), tools: tools, log: log)
    }
}
