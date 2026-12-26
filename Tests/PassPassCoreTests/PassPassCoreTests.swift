import Foundation
import Testing
@testable import PassPassCore

private func prompt(_ text: String = "Installer wants to make changes.", fields: Int = 1, buttons: [String] = ["OK", "Cancel"]) -> Prompt {
    Prompt(owner: "com.apple.SecurityAgent", texts: text.isEmpty ? [] : [text], username: "me", secureFieldCount: fields, buttons: buttons)
}

private func isRefused(_ decision: Policy.Decision) -> Bool {
    if case .refuse = decision { return true }
    return false
}

struct PolicyTests {
    @Test func nothingOpen() {
        #expect(Policy.decide([], expect: []) == .none)
        #expect(Policy.decide([prompt(fields: 0)], expect: []) == .none)
    }

    @Test func fillsTheOnlyPasswordWindow() {
        #expect(Policy.decide([prompt(fields: 0), prompt()], expect: []) == .fill(1))
    }

    @Test func expectationsMustAllMatch() {
        #expect(Policy.decide([prompt()], expect: ["installer", "CHANGES"]) == .fill(0))
        #expect(isRefused(Policy.decide([prompt()], expect: ["installer", "keychain"])))
    }

    @Test func ambiguityIsResolvedOnlyByExpectation() {
        let two = [prompt("App A"), prompt("App B")]
        #expect(isRefused(Policy.decide(two, expect: [])))
        #expect(Policy.decide(two, expect: ["App B"]) == .fill(1))
    }

    @Test func refusesUnsafeWindows() {
        #expect(isRefused(Policy.decide([prompt("security wants to use “passpass: default” in your keychain")], expect: [])))
        #expect(isRefused(Policy.decide([prompt("")], expect: [])))
        #expect(isRefused(Policy.decide([prompt(fields: 2)], expect: [])))
    }

    @Test func touchIDWindowSwitchesToPassword() {
        let touchID = prompt(fields: 0, buttons: ["Cancel", "Use Password..."])
        #expect(Policy.decide([touchID], expect: []) == .press(0, button: "Use Password..."))
        #expect(Policy.decide([prompt(fields: 0, buttons: ["Passwort"])], expect: [], buttonTitles: ["Passwort"]) == .press(0, button: "Passwort"))
    }
}

private final class FakeSource: PromptSource {
    var scans: [[Prompt]]
    var states: [FieldState]
    var actions: [String] = []
    init(scans: [[Prompt]], states: [FieldState] = []) { self.scans = scans; self.states = states }

    func scan() -> [(prompt: Prompt, handle: Int)] {
        let current = scans.count > 1 ? scans.removeFirst() : scans[0]
        return current.enumerated().map { ($1, $0) }
    }
    func press(_ button: String, in handle: Int) { actions.append("press \(button)") }
    func fill(_ handle: Int, username: String?, password: String) { actions.append("fill \(username ?? "-") \(password)") }
    func submit(_ handle: Int) { actions.append("submit") }
    func state(of handle: Int) -> FieldState { states.count > 1 ? states.removeFirst() : states[0] }
}

struct FillerTests {
    private func run(_ source: FakeSource, _ change: (inout FillRequest) -> Void = { _ in }) throws -> Outcome {
        var request = FillRequest()
        request.wait = 1
        change(&request)
        return try Filler(source: source, sleep: { _ in }).run(request) { "pw" }
    }

    @Test func waitsThenFillsAndConfirms() throws {
        let source = FakeSource(scans: [[], [], [prompt()]], states: [.ready, .checking, .gone])
        #expect(try run(source) { $0.username = "admin" } == .accepted(prompt()))
        #expect(source.actions == ["fill admin pw", "submit"])
    }

    @Test func rejectedPasswordIsNotRetried() throws {
        let source = FakeSource(scans: [[prompt()]], states: [.ready, .checking, .ready])
        #expect(try run(source) == .rejected(prompt()))
        #expect(source.actions == ["fill - pw", "submit"])
    }

    @Test func reportsUnconfirmed() throws {
        #expect(try run(FakeSource(scans: [[prompt()]], states: [.ready])) == .unconfirmed(prompt()))
    }

    @Test func pressesTouchIDButtonOnce() throws {
        let touchID = prompt(fields: 0, buttons: ["Use Password…"])
        let source = FakeSource(scans: [[touchID], [touchID], [prompt()]], states: [.gone])
        #expect(try run(source) == .accepted(prompt()))
        #expect(source.actions == ["press Use Password…", "fill - pw", "submit"])
    }

    @Test func dryRunTouchesNothing() throws {
        let source = FakeSource(scans: [[prompt()]])
        #expect(try run(source) { $0.dryRun = true } == .found(prompt()))
        #expect(source.actions.isEmpty)
    }

    @Test func timesOut() throws {
        #expect(try run(FakeSource(scans: [[]])) == .noPrompt)
        let mismatch = FakeSource(scans: [[prompt()]])
        guard case .refused = try run(mismatch, { $0.expect = ["other"] }) else { Issue.record("must refuse"); return }
        #expect(mismatch.actions.isEmpty)
    }
}

struct CommandTests {
    @Test func defaultsToFill() throws {
        #expect(try Command.parse([]) == .fill(.init()))
        var options = Command.FillOptions()
        options.expect = ["a", "b"]
        options.wait = 30
        options.json = true
        #expect(try Command.parse(["--expect", "a", "--expect", "b", "--wait", "30", "--json"]) == .fill(options))
    }

    @Test func statusNeverFills() throws {
        guard case .fill(let options) = try Command.parse(["status"]) else { Issue.record("wrong command"); return }
        #expect(options.dryRun)
    }

    @Test func rejectsBadInput() {
        for arguments in [["--wait", "x"], ["--expect"], ["--expect", ""], ["set", "a", "secret"], ["bogus"], ["fill", "--nope"]] {
            #expect(throws: UsageError.self) { try Command.parse(arguments) }
        }
    }

    @Test func otherCommands() throws {
        #expect(try Command.parse(["set"]) == .set(name: "default"))
        #expect(try Command.parse(["delete", "vm"]) == .delete(name: "vm"))
        #expect(try Command.parse(["--help"]) == .help)
    }
}
