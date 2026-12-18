import Foundation
import Synchronization

struct NamedAccount: Equatable, Sendable {
    var code: String
    var name: String
}

enum AccountNaming {

    static let mostListed = 20

    static func name(of account: [String: Value]) -> String {
        ToolStandard.echo(unclipped(account))
    }

    private static func unclipped(_ account: [String: Value]) -> String {
        if let name = account["name"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return name
        }
        let type = account["type"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let status = account["status"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        switch (type.isEmpty, status.isEmpty) {
        case (false, false): return "\(type) account (\(status))"
        case (false, true): return "\(type) account"
        case (true, false): return "account (\(status))"
        case (true, true): return "account"
        }
    }

    static func accounts(inUser body: String) -> [NamedAccount] {
        guard case .object(let user)? = try? JSONDecoder().decode(Value.self, from: Data(body.utf8)),
            let listed = user["accounts"]?.arrayValue
        else { return [] }
        return listed.compactMap { entry in
            guard case .object(let account) = entry, let code = account["account_number"]?.stringValue,
                let normal = AccountCode.normalise(code)
            else { return nil }
            return NamedAccount(code: normal, name: name(of: account))
        }
    }

    static func account(body: String, code: String) -> NamedAccount {
        guard case .object(let account)? = try? JSONDecoder().decode(Value.self, from: Data(body.utf8)) else {
            return NamedAccount(code: code, name: "account")
        }
        return NamedAccount(code: code, name: name(of: account))
    }

    static func heading(_ accounts: [NamedAccount]) -> String {
        guard !accounts.isEmpty else { return "No account is listed." }
        let shown = accounts.prefix(mostListed).map { "\($0.code) (\($0.name))" }.joined(separator: ", ")
        let more = accounts.count > mostListed ? " and \(accounts.count - mostListed) more" : ""
        return accounts.count == 1 ? "Account \(shown)." : "Accounts: \(shown)\(more)."
    }

    static func object(_ account: NamedAccount) -> TouchedObject {
        TouchedObject(name: account.name, identifier: account.code)
    }
}

final class AccountNames: Sendable {
    private let held = Mutex<[String: String]>([:])

    func name(of code: String) -> String? { held.withLock { $0[code] } }

    func remember(_ accounts: [NamedAccount]) {
        held.withLock { names in accounts.forEach { names[$0.code] = $0.name } }
    }
}
