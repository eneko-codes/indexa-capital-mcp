import Foundation
import Synchronization

public struct ToolReply: Sendable {
    public var content: [ToolOutput.Block]
    public var objects: [TouchedObject]
    public var count: Int?

    init(_ content: [ToolOutput.Block], objects: [TouchedObject], count: Int? = nil) {
        self.content = content
        self.objects = objects
        self.count = count
    }
}

final class Subject: Sendable {
    private let held = Mutex<[TouchedObject]>([])
    var objects: [TouchedObject] { held.withLock { $0 } }
    func set(_ objects: [TouchedObject]) { held.withLock { $0 = objects } }
}

public struct IndexaCapitalTools: ToolHandler {
    @TaskLocal static var subject: Subject?

    private let api: IndexaCapitalAPI
    private let presence: any TokenPresenceSource
    private let timeout: Duration
    private let names = AccountNames()

    public init(
        api: IndexaCapitalAPI, presence: any TokenPresenceSource = KeychainPresence(),
        timeout: Duration = IndexaCapitalTools.defaultTimeout
    ) {
        self.api = api
        self.presence = presence
        self.timeout = timeout
    }

    public static let defaultTimeout = Duration.seconds(45)

    public func handle(_ call: ToolCall) async -> ToolOutput {
        let started = ContinuousClock.now
        let subject = Subject()
        let outcome = await Self.$subject.withValue(subject) {
            await Deadline.run(within: timeout) {
                do throws(ToolError) {
                    return Result<ToolReply, ToolError>.success(try await run(call))
                } catch {
                    return .failure(error)
                }
            }
        }
        switch outcome {
        case .success(let reply)?:
            return ToolOutput(content: reply.content, objects: reply.objects, count: reply.count)
        case .failure(let error)?:
            return failure(error, tool: call.name, since: started, objects: subject.objects)
        case nil:
            return failure(
                .timedOut(seconds: Int(timeout.components.seconds)), tool: call.name, since: started,
                objects: subject.objects)
        }
    }

    private func failure(
        _ error: ToolError, tool: String, since started: ContinuousClock.Instant, objects: [TouchedObject]
    ) -> ToolOutput {
        Diagnostics.toolFailed(tool, error: error, since: started)
        return ToolOutput(failure: Diagnostics.kind(of: error), text: error.text, objects: objects)
    }

    private func concerning(_ objects: TouchedObject...) {
        Self.subject?.set(objects)
    }

    private func run(_ call: ToolCall) async throws(ToolError) -> ToolReply {
        guard let endpoint = ToolCatalog.endpoint(named: call.name) else {
            throw .unknownTool(call.name)
        }
        let arguments = Arguments(call.arguments)
        try arguments.refuseUnknown(allowed: endpoint.argumentNames)
        if endpoint == .status { return status() }
        var account = ""
        if endpoint.needsAccount {
            guard let code = AccountCode.normalise(arguments.account) else { throw .invalidAccount }
            account = code
            concerning(TouchedObject(name: names.name(of: code) ?? "account", identifier: code))
        }
        var selection: PerformanceSelection?
        if endpoint == .performance { selection = try PerformanceSelection(arguments: arguments) }

        let path = endpoint.path(account: account)
        let body = try await api.get(path, byteLimit: endpoint.byteLimit)

        let accounts: [NamedAccount]
        switch endpoint {
        case .user: accounts = AccountNaming.accounts(inUser: body)
        case .account: accounts = [AccountNaming.account(body: body, code: account)]
        default: accounts = [NamedAccount(code: account, name: await name(of: account))]
        }
        names.remember(accounts)
        let objects = Array(accounts.prefix(AccountNaming.mostListed).map(AccountNaming.object))
        concerning(objects)
        let heading = AccountNaming.heading(accounts)

        var data: [ToolOutput.Block]
        if let selection {
            data = try PerformanceResponse.select(body, selection, path: path, reserving: heading.utf16.count)
        } else {
            let characters = heading.utf16.count + body.utf16.count
            guard characters <= ToolStandard.longestResult else {
                throw .responseTooLong(path: path, characters: characters)
            }
            data = [.text(body)]
        }
        return ToolReply([.text(heading)] + data, objects: objects, count: accounts.count)
    }

    private func concerning(_ objects: [TouchedObject]) {
        Self.subject?.set(objects)
    }

    private func name(of code: String) async -> String {
        if let known = names.name(of: code) { return known }
        guard let body = try? await api.get(
            ToolCatalog.Endpoint.account.path(account: code), byteLimit: IndexaCapitalAPI.maximumBodyBytes)
        else { return "account" }
        return AccountNaming.account(body: body, code: code).name
    }

    private func status() -> ToolReply {
        let state: String
        switch presence.presence() {
        case .configured:
            state = "configured: the item exists, and only a call to the API shows whether the token is accepted"
        case .missing:
            state =
                "not configured. Store it with: security add-generic-password -s \(KeychainTokenSource.service) -a \"$USER\" -U -w (it asks for the token in a secure prompt)"
        case .undetermined:
            state = "could not be determined without a Keychain dialog (is the login Keychain locked?)"
        }
        let text = """
            server: \(IndexaCapitalMCPServer.name) \(IndexaCapitalMCPServer.version)
            api: \(IndexaCapitalAPI.baseURL), not contacted by this tool
            token: \(state)
            """
        return ToolReply([.text(text)], objects: [])
    }
}
