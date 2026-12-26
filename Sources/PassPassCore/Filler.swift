import Foundation

public enum FieldState: Equatable, Sendable { case ready, checking, gone }

/// Access to live system windows; replaced by a fake in tests.
public protocol PromptSource {
    associatedtype Handle
    func scan() -> [(prompt: Prompt, handle: Handle)]
    func press(_ button: String, in handle: Handle) throws
    func fill(_ handle: Handle, username: String?, password: String) throws
    func submit(_ handle: Handle) throws
    func state(of handle: Handle) -> FieldState
}

public enum Outcome: Equatable, Sendable {
    case accepted(Prompt)
    case rejected(Prompt)
    case unconfirmed(Prompt)
    case found(Prompt)
    case refused(String)
    case noPrompt
}

public struct FillRequest: Sendable {
    public var expect: [String] = []
    public var username: String?
    public var buttonTitles = Policy.passwordButtonTitles
    public var wait: TimeInterval = 10
    public var confirmTimeout: TimeInterval = 15
    public var dryRun = false
    public init() {}
}

public struct Filler<Source: PromptSource> {
    let source: Source
    let pollInterval: TimeInterval
    let sleep: (TimeInterval) -> Void

    public init(source: Source, pollInterval: TimeInterval = 0.2, sleep: @escaping (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }) {
        self.source = source
        self.pollInterval = pollInterval
        self.sleep = sleep
    }

    /// Types the password at most once, so a wrong one cannot lock the account.
    public func run(_ request: FillRequest, password: () throws -> String) throws -> Outcome {
        var elapsed: TimeInterval = 0
        var pressed = false
        var refusal: String?
        while true {
            let found = source.scan()
            switch Policy.decide(found.map(\.prompt), expect: request.expect, buttonTitles: request.buttonTitles) {
            case .fill(let index):
                let (prompt, handle) = found[index]
                if request.dryRun { return .found(prompt) }
                try source.fill(handle, username: request.username, password: password())
                try source.submit(handle)
                return confirm(prompt, handle, timeout: request.confirmTimeout)
            case .press(let index, let button):
                if request.dryRun { return .found(found[index].prompt) }
                if !pressed {
                    try source.press(button, in: found[index].handle)
                    pressed = true
                }
            case .refuse(let reason): refusal = reason
            case .none: refusal = nil
            }
            guard elapsed < request.wait else { return refusal.map(Outcome.refused) ?? .noPrompt }
            sleep(pollInterval)
            elapsed += pollInterval
        }
    }

    private func confirm(_ prompt: Prompt, _ handle: Source.Handle, timeout: TimeInterval) -> Outcome {
        var elapsed: TimeInterval = 0
        var wasChecking = false
        while elapsed < timeout {
            switch source.state(of: handle) {
            case .gone: return .accepted(prompt)
            case .checking: wasChecking = true
            case .ready: if wasChecking { return .rejected(prompt) }
            }
            sleep(pollInterval / 4)
            elapsed += pollInterval / 4
        }
        return .unconfirmed(prompt)
    }
}
