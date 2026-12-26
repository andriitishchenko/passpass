import Foundation

public struct UsageError: Error, Equatable, CustomStringConvertible {
    public let description: String
    public init(description: String) { self.description = description }
}

public enum Command: Equatable, Sendable {
    case fill(FillOptions)
    case set(name: String)
    case delete(name: String)
    case list, doctor, help

    public struct FillOptions: Equatable, Sendable {
        public var name = "default"
        public var expect: [String] = []
        public var username: String?
        public var buttons: [String] = []
        public var wait: TimeInterval = 10
        public var dryRun = false
        public var json = false
        public init() {}
    }

    public static func parse(_ arguments: [String]) throws -> Command {
        var rest = arguments
        let verb = rest.first.map { $0.hasPrefix("-") && !["-h", "--help"].contains($0) } ?? true ? "fill" : rest.removeFirst()
        switch verb {
        case "fill", "status":
            var options = try parseFill(rest)
            if verb == "status" { options.dryRun = true }
            return .fill(options)
        case "set": return .set(name: try optionalName(rest))
        case "delete": return .delete(name: try optionalName(rest))
        case "list": return .list
        case "doctor": return .doctor
        case "help", "-h", "--help": return .help
        default: throw UsageError(description: "unknown command \"\(verb)\"")
        }
    }

    private static func optionalName(_ rest: [String]) throws -> String {
        guard rest.count <= 1, rest.first?.hasPrefix("-") != true else {
            throw UsageError(description: "expected at most one entry name; the password is never an argument")
        }
        return rest.first ?? "default"
    }

    private static func parseFill(_ arguments: [String]) throws -> FillOptions {
        var options = FillOptions()
        var iterator = arguments.makeIterator()
        func value(_ flag: String) throws -> String {
            guard let value = iterator.next(), !value.isEmpty else { throw UsageError(description: "\(flag) needs a value") }
            return value
        }
        while let flag = iterator.next() {
            switch flag {
            case "--name": options.name = try value(flag)
            case "--expect": options.expect.append(try value(flag))
            case "--user": options.username = try value(flag)
            case "--button": options.buttons.append(try value(flag))
            case "--wait":
                guard let seconds = TimeInterval(try value(flag)), (0...3600).contains(seconds) else {
                    throw UsageError(description: "--wait needs seconds from 0 to 3600")
                }
                options.wait = seconds
            case "--dry-run": options.dryRun = true
            case "--json": options.json = true
            default: throw UsageError(description: "unknown option \"\(flag)\"")
            }
        }
        return options
    }
}

/// Result as reported to the caller: exit code, short status and explanation.
public struct Report: Codable, Equatable, Sendable {
    public var status: String
    public var exitCode: Int32
    public var message: String
    public var prompt: Prompt?

    public init(status: String, exitCode: Int32, message: String, prompt: Prompt? = nil) {
        self.status = status
        self.exitCode = exitCode
        self.message = message
        self.prompt = prompt
    }

    public init(_ outcome: Outcome) {
        switch outcome {
        case .accepted(let p): self.init(status: "accepted", exitCode: 0, message: "password submitted, the window closed", prompt: p)
        case .found(let p): self.init(status: "found", exitCode: 0, message: "password window found, nothing was entered", prompt: p)
        case .noPrompt: self.init(status: "no_prompt", exitCode: 3, message: "no system password window appeared")
        case .refused(let why): self.init(status: "refused", exitCode: 4, message: why)
        case .rejected(let p): self.init(status: "rejected", exitCode: 5, message: "the system rejected the password; do not retry, ask the user", prompt: p)
        case .unconfirmed(let p): self.init(status: "unconfirmed", exitCode: 8, message: "password submitted, but the window is still open", prompt: p)
        }
    }
}
