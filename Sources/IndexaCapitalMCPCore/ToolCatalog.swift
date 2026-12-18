import Foundation

public enum ToolCatalog {

    public static let statusName = "indexa_capital_status"
    public static let userName = "indexa_capital_get_user"
    public static let accountName = "indexa_capital_get_account"
    public static let portfolioName = "indexa_capital_get_portfolio"
    public static let performanceName = "indexa_capital_get_performance"

    enum Endpoint {
        case status
        case user
        case account
        case portfolio
        case performance

        var needsAccount: Bool { self != .user && self != .status }

        var argumentNames: [String] {
            switch self {
            case .status, .user: []
            case .account, .portfolio: ["account"]
            case .performance:
                ["account", PerformanceResponse.fromArgument, PerformanceResponse.toArgument,
                 PerformanceResponse.projectionArgument]
            }
        }

        var byteLimit: Int {
            self == .performance ? PerformanceResponse.maximumBodyBytes : IndexaCapitalAPI.maximumBodyBytes
        }

        func path(account: String) -> String {
            switch self {
            case .status: ""
            case .user: "/users/me"
            case .account: "/accounts/\(account)"
            case .portfolio: "/accounts/\(account)/portfolio"
            case .performance: "/accounts/\(account)/performance"
            }
        }
    }

    static func endpoint(named name: String) -> Endpoint? {
        switch name {
        case statusName: .status
        case userName: .user
        case accountName: .account
        case portfolioName: .portfolio
        case performanceName: .performance
        default: nil
        }
    }

    public static func all() -> [Tool] {
        [account, performance, portfolio, status, user]
    }

    private static let noArguments: Value = [
        "type": "object", "properties": [:], "required": [], "additionalProperties": false,
    ]

    private static let accountProperty: Value = [
        "type": "string",
        "description": .string(
            "Indexa Capital account code (for example ABCD1234), as indexa_capital_get_user lists it. \(AccountCode.lengths.lowerBound) to \(AccountCode.lengths.upperBound) characters from A-Z and 0-9; lowercase is accepted"
        ),
    ]

    private static let accountArgument: Value = [
        "type": "object",
        "properties": ["account": accountProperty],
        "required": ["account"],
        "additionalProperties": false,
    ]

    private static let performanceArguments: Value = [
        "type": "object",
        "properties": [
            "account": accountProperty,
            PerformanceResponse.fromArgument: [
                "type": "string",
                "description":
                    "First day of daily data to include, as YYYY-MM-DD, inclusive. Without from_date and to_date, no daily data is returned. With to_date alone, the range starts at the first day there is",
            ],
            PerformanceResponse.toArgument: [
                "type": "string",
                "description": .string(
                    "Last day of daily data to include, as YYYY-MM-DD, inclusive. With from_date alone, the range ends at the last day there is. A range may hold at most \(PerformanceResponse.maximumDays) days"
                ),
            ],
            PerformanceResponse.projectionArgument: [
                "type": "boolean",
                "description":
                    "Include the monthly projection of expected, best and worst outcomes. Left out by default",
            ],
        ],
        "required": ["account"],
        "additionalProperties": false,
    ]

    private static let readOnly = Tool.Annotations(
        readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: true)

    private static let local = Tool.Annotations(
        readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false)

    static let status = Tool(
        name: statusName,
        title: "Indexa Capital token status",
        description: """
            Checks whether an API token is stored in this Mac's login Keychain, in the item the other tools read (service \(KeychainTokenSource.service), account your macOS user name). It makes no request to Indexa Capital and never reads the token: only whether the item exists, and it shows no Keychain dialog.

            Returns three text lines: server (this server and its version), api (the host the other tools call, which this tool does not contact) and token (configured, not configured, or could not be determined without a Keychain dialog). When the token is not configured it also gives the command that stores it, which asks for the token in a secure prompt.
            """,
        inputSchema: noArguments, annotations: local, effect: .read, on: "token")

    static let user = Tool(
        name: userName,
        title: "Indexa Capital user and accounts",
        description: """
            Reads the authenticated user's data and the list of their accounts, with their codes, from the Indexa Capital API (GET /users/me).

            Returns two text blocks. The first names each account beside its code (its name when the API gives one, otherwise its type and status). The second is the API's JSON unmodified: the user's data and an accounts list in which each account's code is the account_number member.

            Refuses a result longer than \(ToolStandard.longestResult) characters, the line that names the account included, answering with its size.
            """,
        inputSchema: noArguments, annotations: readOnly, effect: .read, on: "user")

    static let account = Tool(
        name: accountName,
        title: "Indexa Capital account details",
        description: """
            Reads the basic information of one account, its status and its risk profile, from the Indexa Capital API (GET /accounts/{account}).

            Returns two text blocks. The first names the account beside its code (its name when the API gives one, otherwise its type and status). The second is the API's JSON unmodified.

            Refuses a result longer than \(ToolStandard.longestResult) characters, the line that names the account included, answering with its size.
            """,
        inputSchema: accountArgument, annotations: readOnly, effect: .read, on: "account")

    static let portfolio = Tool(
        name: portfolioName,
        title: "Indexa Capital portfolio",
        description: """
            Reads the current portfolio of one account, its positions and its valuation, from the Indexa Capital API (GET /accounts/{account}/portfolio). To name the account it may also read the account's own details once (GET /accounts/{account}).

            Returns two text blocks. The first names the account beside its code (its name when the API gives one, otherwise its type and status). The second is the API's JSON unmodified.

            Refuses a result longer than \(ToolStandard.longestResult) characters, the line that names the account included, answering with its size.
            """,
        inputSchema: accountArgument, annotations: readOnly, effect: .read, on: "account portfolio")

    static let performance = Tool(
        name: performanceName,
        title: "Indexa Capital performance",
        description: """
            Reads the performance of one account, its returns, volatility and monthly history, from the Indexa Capital API (GET /accounts/{account}/performance). To name the account it may also read the account's own details once (GET /accounts/{account}). Daily data (valuation, cash flows and return index per day) is read only for the days that from_date and to_date select, at most \(PerformanceResponse.maximumDays) per call, and the projection only when projection is true.

            Returns text blocks: the first names the account beside its code (its name when the API gives one, otherwise its type and status); the last is the API's JSON with the summary and the parts asked for, its keys sorted and its numbers in their shortest form; a block between them is a notice.

            Refuses a result longer than \(ToolStandard.longestResult) characters, answering with its size, and a range of more than \(PerformanceResponse.maximumDays) days.
            """,
        inputSchema: performanceArguments, annotations: readOnly, effect: .read, on: "account performance")
}

enum AccountCode {

    static let lengths = 6...10

    static func normalise(_ raw: String) -> String? {
        let code = String(
            raw.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.map { scalar in
                ("a"..."z").contains(scalar) ? Character(Unicode.Scalar(scalar.value - 32)!) : Character(scalar)
            })
        let scalars = code.unicodeScalars
        guard lengths.contains(scalars.count),
            scalars.allSatisfy({ ("A"..."Z").contains($0) || ("0"..."9").contains($0) })
        else { return nil }
        return code
    }
}
