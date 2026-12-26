import Darwin
import Foundation
import PassPassCore

let help = """
passpass - enters a stored password into the active macOS system password window

  passpass [fill] [options]   wait for a system password window, fill and submit it
  passpass status [options]   same search, but only report the window
  passpass set [name]         store a password (hidden input, or one line on stdin)
  passpass delete [name]      remove a stored password
  passpass list               names of stored passwords
  passpass doctor             check permissions and setup

Options for fill/status:
  --expect TEXT   fill only if the window text contains TEXT (repeatable, all must match)
  --name NAME     which stored password to use (default: "default")
  --user NAME     put this into the user name field first
  --wait SECONDS  how long to wait for the window (default: 10)
  --button TITLE  extra title of the button that switches Touch ID to password entry
  --dry-run       find and report the window, enter nothing
  --json          machine-readable result

Exit codes: 0 done, 1 error, 2 usage, 3 no window, 4 refused, 5 password rejected,
            6 no Accessibility permission, 7 no stored password, 8 not confirmed

For agents: run the command that raises the window in the background, then run
  passpass --expect "<text you expect in the window>" --json
The password is entered once and never printed. On code 4 or 5 stop and ask the user.
"""

func printError(_ text: String) { FileHandle.standardError.write(Data((text + "\n").utf8)) }

func finish(_ report: Report, json: Bool) -> Never {
    if json {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        print(String(decoding: (try? encoder.encode(report)) ?? Data(), as: UTF8.self))
    } else {
        let details = report.prompt.map { "\n" + $0.texts.map { "  | " + $0.replacingOccurrences(of: "\n", with: "\n  | ") }.joined(separator: "\n") } ?? ""
        if report.exitCode == 0 { print(report.message + details) } else { printError("passpass: " + report.message + details) }
    }
    exit(report.exitCode)
}

/// One line per attempt in ~/Library/Logs/passpass.log, so the user can see what was approved.
func log(_ report: Report) {
    let url = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Logs/passpass.log")
    let text = report.prompt?.texts.joined(separator: " / ").replacingOccurrences(of: "\n", with: " ") ?? report.message
    let line = Data("\(Date().ISO8601Format()) \(report.status) \(text)\n".utf8)
    let descriptor = open(url.path, O_WRONLY | O_APPEND | O_CREAT, 0o600)
    guard descriptor >= 0 else { return printError("passpass: cannot write \(url.path)") }
    try? FileHandle(fileDescriptor: descriptor, closeOnDealloc: true).write(contentsOf: line)
}

func hiddenInput(_ prompt: String) -> String? {
    var buffer = [CChar](repeating: 0, count: 1024)
    guard readpassphrase(prompt, &buffer, buffer.count, RPP_REQUIRE_TTY) != nil else { return nil }
    return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
}

func newPassword() throws -> String {
    guard isatty(STDIN_FILENO) == 1 else {
        guard let line = readLine(), !line.isEmpty else { throw UsageError(description: "empty password on stdin") }
        return line
    }
    guard let first = hiddenInput("Password: "), !first.isEmpty else { throw UsageError(description: "empty password") }
    guard hiddenInput("Repeat: ") == first else { throw UsageError(description: "the passwords do not match") }
    return first
}

let store = SecretStore()
var json = false
do {
    switch try Command.parse(Array(CommandLine.arguments.dropFirst())) {
    case .help: print(help)
    case .set(let name):
        try store.set(newPassword(), name: name)
        print("saved \"\(name)\"")
    case .delete(let name): print(try store.delete(name) ? "deleted \"\(name)\"" : "\"\(name)\" is not stored")
    case .list: try store.names().forEach { print($0) }
    case .doctor:
        let trusted = SystemPromptSource.isTrusted(askUser: true)
        let names = try store.names()
        print("Accessibility: \(trusted ? "ok" : "missing - allow the app that runs passpass (terminal or agent) in System Settings > Privacy & Security > Accessibility")")
        print("Stored passwords: \(names.isEmpty ? "none - run: passpass set" : names.joined(separator: ", "))")
        exit(trusted ? (names.isEmpty ? 7 : 0) : 6)
    case .fill(let options):
        json = options.json
        guard SystemPromptSource.isTrusted(askUser: false) else {
            finish(Report(status: "no_accessibility", exitCode: 6, message: "no Accessibility permission; run: passpass doctor"), json: json)
        }
        if !options.dryRun, try !store.names().contains(options.name) {
            finish(Report(status: "no_password", exitCode: 7, message: "no stored password \"\(options.name)\"; the user must run: passpass set \(options.name)"), json: json)
        }
        var request = FillRequest()
        request.expect = options.expect
        request.username = options.username
        request.buttonTitles += options.buttons
        request.wait = options.wait
        request.dryRun = options.dryRun
        let outcome = try Filler(source: SystemPromptSource()).run(request) {
            guard let password = try store.get(options.name) else { throw UsageError(description: "the stored password disappeared") }
            return password
        }
        let report = Report(outcome)
        if !options.dryRun { log(report) }
        finish(report, json: json)
    }
} catch let error as UsageError {
    printError("passpass: \(error)\nRun passpass help")
    exit(2)
} catch {
    finish(Report(status: "error", exitCode: 1, message: "\(error)"), json: json)
}
