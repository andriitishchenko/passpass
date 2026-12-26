import Foundation

/// What is visible in one system authentication window. Never contains the password.
public struct Prompt: Equatable, Sendable, Codable {
    public var owner: String
    public var texts: [String]
    public var username: String?
    public var secureFieldCount: Int
    public var buttons: [String]

    public init(owner: String, texts: [String], username: String?, secureFieldCount: Int, buttons: [String]) {
        self.owner = owner
        self.texts = texts
        self.username = username
        self.secureFieldCount = secureFieldCount
        self.buttons = buttons
    }

    /// Button that switches a Touch ID window to password entry.
    public func passwordButton(titles: [String]) -> String? {
        guard secureFieldCount == 0 else { return nil }
        return buttons.first { button in titles.contains { normalized($0) == normalized(button) } }
    }
}

func normalized(_ text: String) -> String {
    text.replacingOccurrences(of: "…", with: "...")
        .replacingOccurrences(of: "\u{00A0}", with: " ")
        .lowercased()
}

public enum Policy {
    /// Keychain label of our own item; prompts that mention it are never answered.
    public static let ownLabel = "passpass"
    public static let passwordButtonTitles = ["Use Password…", "Использовать пароль…", "Використати пароль…"]

    public enum Decision: Equatable, Sendable {
        case none
        case fill(Int)
        case press(Int, button: String)
        case refuse(String)
    }

    public static func decide(_ prompts: [Prompt], expect: [String], buttonTitles: [String] = passwordButtonTitles) -> Decision {
        let candidates = prompts.indices.filter {
            prompts[$0].secureFieldCount > 0 || prompts[$0].passwordButton(titles: buttonTitles) != nil
        }
        guard !candidates.isEmpty else { return .none }

        let matching = candidates.filter { index in
            let text = normalized(prompts[index].texts.joined(separator: "\n"))
            return expect.allSatisfy { text.contains(normalized($0)) }
        }
        guard let index = matching.first else {
            return .refuse("a password window is open, but its text does not match --expect")
        }
        guard matching.count == 1 else {
            return .refuse("\(matching.count) password windows match; narrow it down with --expect")
        }

        let prompt = prompts[index]
        let text = normalized(prompt.texts.joined(separator: "\n"))
        guard !text.isEmpty else { return .refuse("the window text is unreadable") }
        guard !text.contains(ownLabel) else {
            return .refuse("the window asks for access to passpass's own keychain item")
        }
        if let button = prompt.passwordButton(titles: buttonTitles) { return .press(index, button: button) }
        guard prompt.secureFieldCount == 1 else {
            return .refuse("the window has \(prompt.secureFieldCount) password fields (password change?)")
        }
        return .fill(index)
    }
}
