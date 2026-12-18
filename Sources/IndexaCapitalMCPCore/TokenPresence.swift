import Foundation
import LocalAuthentication
import Security

public enum TokenPresence: Sendable, Equatable {
    case configured
    case missing
    case undetermined
}

public protocol TokenPresenceSource: Sendable {
    func presence() -> TokenPresence
}

public struct KeychainPresence: TokenPresenceSource {
    private let service: String
    private let account: String

    public init() {
        self.init(service: KeychainTokenSource.service, account: ProcessInfo.processInfo.environment["USER"] ?? "")
    }

    init(service: String, account: String) {
        self.service = service
        self.account = account
    }

    public func presence() -> TokenPresence {
        let context = LAContext()
        context.interactionNotAllowed = true
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecUseAuthenticationContext as String: context,
        ]
        switch SecItemCopyMatching(query as CFDictionary, nil) {
        case errSecSuccess: return .configured
        case errSecItemNotFound: return .missing
        default: return .undetermined
        }
    }
}
