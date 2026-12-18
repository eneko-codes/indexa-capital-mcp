import Foundation

struct Arguments {
    private let values: [String: Value]

    init(_ values: [String: Value]?) {
        self.values = values ?? [:]
    }

    func refuseUnknown(allowed: [String]) throws(ToolError) {
        let unknown = values.keys.filter { !allowed.contains($0) }.sorted()
        if !unknown.isEmpty { throw .unknownArguments(unknown, allowed: allowed) }
    }

    private func given(_ name: String) -> Value? {
        guard let raw = values[name], !raw.isNull else { return nil }
        return raw
    }

    var account: String {
        given("account")?.stringValue ?? ""
    }

    func day(_ name: String) throws(ToolError) -> Day? {
        guard let raw = given(name) else { return nil }
        guard let day = raw.stringValue.flatMap(Day.init(argument:)) else {
            throw .invalidDate(argument: name)
        }
        return day
    }

    func bool(_ name: String, default fallback: Bool) throws(ToolError) -> Bool {
        guard let raw = given(name) else { return fallback }
        guard let flag = raw.boolValue else {
            throw .badArgument(name: name, reason: "true or false was expected")
        }
        return flag
    }
}
