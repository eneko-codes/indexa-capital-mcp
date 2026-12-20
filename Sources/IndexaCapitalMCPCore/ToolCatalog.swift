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
        "description": "Indexa Capital account code.",
        "minLength": .int(AccountCode.lengths.lowerBound),
        "maxLength": .int(AccountCode.lengths.upperBound),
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
                "description": "First day of daily data, inclusive, as YYYY-MM-DD.",
            ],
            PerformanceResponse.toArgument: [
                "type": "string",
                "description": "Last day of daily data, inclusive, as YYYY-MM-DD.",
            ],
            PerformanceResponse.projectionArgument: [
                "type": "boolean",
                "description": "Include the monthly projection.",
                "default": false,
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
        description: "Checks whether an API token is stored in the login Keychain.",
        inputSchema: noArguments, annotations: local, effect: .read, on: "token")

    static let user = Tool(
        name: userName,
        title: "Indexa Capital user and accounts",
        description: "Reads the authenticated user and the list of their accounts.",
        inputSchema: noArguments, annotations: readOnly, effect: .read, on: "user")

    static let account = Tool(
        name: accountName,
        title: "Indexa Capital account details",
        description: "Reads the basic information, status and risk profile of one account.",
        inputSchema: accountArgument, annotations: readOnly, effect: .read, on: "account")

    static let portfolio = Tool(
        name: portfolioName,
        title: "Indexa Capital portfolio",
        description: "Reads the current portfolio, positions and valuation of one account.",
        inputSchema: accountArgument, annotations: readOnly, effect: .read, on: "account portfolio")

    static let performance = Tool(
        name: performanceName,
        title: "Indexa Capital performance",
        description: "Reads the performance of one account, with optional daily data and monthly projection.",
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
