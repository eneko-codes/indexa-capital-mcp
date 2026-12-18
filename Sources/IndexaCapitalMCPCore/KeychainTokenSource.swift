import Foundation
import Synchronization

public struct KeychainTokenSource: TokenSource {

    static let service = "indexa-capital-api"

    static let defaultTimeout = Duration.seconds(10)

    static let longestOutput = 4096

    private let executable: URL
    private let arguments: [String]
    private let timeout: Duration

    public init() {
        self.init(
            executable: URL(fileURLWithPath: "/usr/bin/security"),
            arguments: [
                "find-generic-password", "-s", Self.service,
                "-a", ProcessInfo.processInfo.environment["USER"] ?? "", "-w",
            ],
            timeout: Self.defaultTimeout)
    }

    init(executable: URL, arguments: [String], timeout: Duration) {
        self.executable = executable
        self.arguments = arguments
        self.timeout = timeout
    }

    private enum Outcome: Sendable {
        case printed(Data)
        case failed
        case timedOut
    }

    private final class ResumeOnce: Sendable {
        private let continuation: Mutex<CheckedContinuation<Outcome, Never>?>

        init(_ continuation: CheckedContinuation<Outcome, Never>) {
            self.continuation = Mutex(continuation)
        }

        @discardableResult
        func resume(_ outcome: Outcome) -> Bool {
            continuation.withLock { pending in
                guard let waiting = pending else { return false }
                pending = nil
                waiting.resume(returning: outcome)
                return true
            }
        }
    }

    public func token() async throws(ToolError) -> String {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let output = Pipe()
        process.standardOutput = output

        let seconds = Double(timeout.components.seconds) + Double(timeout.components.attoseconds) / 1e18

        let outcome = await withCheckedContinuation { (continuation: CheckedContinuation<Outcome, Never>) in
            let once = ResumeOnce(continuation)
            do {
                try process.run()
            } catch {
                once.resume(.failed)
                return
            }
            Thread.detachNewThread {
                guard let printed = Self.read(output.fileHandleForReading) else {
                    once.resume(.failed)
                    process.terminate()
                    return
                }
                process.waitUntilExit()
                let succeeded = process.terminationReason == .exit && process.terminationStatus == 0
                once.resume(succeeded ? .printed(printed) : .failed)
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds) {
                if once.resume(.timedOut) { process.terminate() }
            }
        }

        switch outcome {
        case .printed(let data):
            let token = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !token.isEmpty else { throw .keychainUnreadable }
            return token
        case .failed:
            throw .keychainUnreadable
        case .timedOut:
            throw .keychainTimedOut
        }
    }

    private static func read(_ handle: FileHandle) -> Data? {
        var printed = Data()
        do {
            while let chunk = try handle.read(upToCount: longestOutput + 1 - printed.count), !chunk.isEmpty {
                printed.append(chunk)
                if printed.count > longestOutput { return nil }
            }
        } catch {
            return nil
        }
        return printed
    }
}
