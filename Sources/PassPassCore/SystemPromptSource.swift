import AppKit
import ApplicationServices
import Security

public struct PromptError: Error, CustomStringConvertible {
    public let description: String
    init(_ description: String) { self.description = description }
}

/// Reads and drives windows of Apple's own authentication processes through Accessibility.
public struct SystemPromptSource: PromptSource {
    public struct Handle {
        let pid: pid_t
        let window: AXUIElement
        let secureField: AXUIElement?
        let usernameField: AXUIElement?
        let buttons: [(title: String, element: AXUIElement)]
    }

    static let owners = [
        "com.apple.SecurityAgent",
        "com.apple.LocalAuthentication.UIAgent",
        "com.apple.LocalAuthenticationRemoteService",
    ]

    public init() {}

    public static func isTrusted(askUser: Bool) -> Bool {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": askUser] as CFDictionary)
    }

    public func scan() -> [(prompt: Prompt, handle: Handle)] {
        windowOwners().flatMap { pid -> [(prompt: Prompt, handle: Handle)] in
            guard let owner = Self.verifiedOwner(pid) else { return [] }
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 2)
            return (app.attribute("AXWindows") as? [AXUIElement] ?? []).map { read($0, pid: pid, owner: owner) }
        }
    }

    public func press(_ button: String, in handle: Handle) throws {
        guard let target = handle.buttons.first(where: { $0.title == button }) else { throw PromptError("button \"\(button)\" is gone") }
        try check(AXUIElementPerformAction(target.element, kAXPressAction as CFString), "press \"\(button)\"")
    }

    public func fill(_ handle: Handle, username: String?, password: String) throws {
        guard let field = handle.secureField, Self.verifiedOwner(handle.pid) != nil else { throw PromptError("the password field is gone") }
        if let username {
            guard let usernameField = handle.usernameField else { throw PromptError("the window has no user name field") }
            try check(AXUIElementSetAttributeValue(usernameField, kAXValueAttribute as CFString, username as CFString), "set the user name")
        }
        try check(AXUIElementSetAttributeValue(field, kAXFocusedAttribute as CFString, kCFBooleanTrue), "focus the password field")
        try check(AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, password as CFString), "set the password")
        // Let the window enable its default button before Return arrives.
        Thread.sleep(forTimeInterval: 0.2)
    }

    /// Return goes only to the authentication process, never to whatever app is in front.
    public func submit(_ handle: Handle) throws {
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: 36, keyDown: down) else { throw PromptError("cannot create a key event") }
            event.flags = []
            event.postToPid(handle.pid)
        }
    }

    public func state(of handle: Handle) -> FieldState {
        guard let field = handle.secureField else { return .gone }
        var value: CFTypeRef?
        switch AXUIElementCopyAttributeValue(field, kAXEnabledAttribute as CFString, &value) {
        case .success: return (value as? Bool) == false ? .checking : .ready
        case .invalidUIElement: return .gone
        default: return windowOwners().contains(handle.pid) ? .checking : .gone
        }
    }

    private func check(_ error: AXError, _ action: String) throws {
        guard error == .success else { throw PromptError("cannot \(action) (AXError \(error.rawValue))") }
    }

    private func windowOwners() -> [pid_t] {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return Set(windows.compactMap { $0[kCGWindowOwnerPID as String] as? pid_t }).sorted()
    }

    /// The code signature, not the name, decides: a look-alike window never gets the password.
    static func verifiedOwner(_ pid: pid_t) -> String? {
        var code: SecCode?
        guard SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributePid: pid] as CFDictionary, [], &code) == errSecSuccess, let code else { return nil }
        return owners.first { identifier in
            var requirement: SecRequirement?
            SecRequirementCreateWithString("anchor apple and identifier \"\(identifier)\"" as CFString, [], &requirement)
            guard let requirement else { return false }
            return SecCodeCheckValidity(code, [], requirement) == errSecSuccess
        }
    }

    private func read(_ window: AXUIElement, pid: pid_t, owner: String) -> (prompt: Prompt, handle: Handle) {
        var texts: [String] = [], secure: [AXUIElement] = [], plain: [AXUIElement] = []
        var buttons: [(title: String, element: AXUIElement)] = []
        func visit(_ element: AXUIElement, depth: Int) {
            switch element.attribute(kAXRoleAttribute) as? String {
            case kAXStaticTextRole:
                if let text = element.attribute(kAXValueAttribute) as? String, !text.isEmpty { texts.append(text) }
            case kAXButtonRole:
                let title = [kAXTitleAttribute, kAXDescriptionAttribute].lazy
                    .compactMap { element.attribute($0) as? String }.first { !$0.isEmpty }
                if let title { buttons.append((title, element)) }
            case kAXTextFieldRole:
                if element.attribute(kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole { secure.append(element) } else { plain.append(element) }
            default: break
            }
            guard depth < 20 else { return }
            for child in element.attribute(kAXChildrenAttribute) as? [AXUIElement] ?? [] { visit(child, depth: depth + 1) }
        }
        visit(window, depth: 0)
        let prompt = Prompt(
            owner: owner, texts: texts, username: plain.first?.attribute(kAXValueAttribute) as? String,
            secureFieldCount: secure.count, buttons: buttons.map(\.title))
        return (prompt, Handle(pid: pid, window: window, secureField: secure.first, usernameField: plain.first, buttons: buttons))
    }
}

private extension AXUIElement {
    func attribute(_ name: String) -> AnyObject? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(self, name as CFString, &value)
        return value
    }
}
