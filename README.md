# passpass

A command line tool for macOS 14+ that finds the active system password dialog, enters a saved password and reports the result. Swift 6, no dependencies.

<a href="https://ko-fi.com/W3R22DEK1W?utm_source=passpass-readme"><img src="https://ko-fi.com/img/githubbutton_sm.svg" alt="Support me on Ko-fi"></a>

## Installation

Download the signed package from [Releases](https://github.com/andriitishchenko/passpass/releases). It installs `passpass` to `/usr/local/bin`. Or use Homebrew:

```bash
brew tap andriitishchenko/passpass https://github.com/andriitishchenko/passpass
```

```bash
brew install --cask passpass
```

Or build from source:

```bash
scripts/install.sh
```

Installs to `~/.local/bin` (pass another folder as an argument to change it).

```bash
passpass set
```

```bash
passpass doctor
```

`doctor` checks the Accessibility permission. Grant it to the app that launches `passpass` (your terminal or agent).

## Instructions for agents

1. Run the command that triggers the system dialog in the background.
2. Run `passpass --expect "<text that must be in the dialog>" --json`.
3. Act on the exit code:

| Code | Meaning | What to do |
|---|---|---|
| 0 | password submitted, dialog closed | continue |
| 3 | dialog did not appear | check the command or increase `--wait` |
| 4 | refused: different text, several dialogs, unsafe dialog | read `message`, ask the user |
| 5 | password rejected | do not retry, ask the user |
| 6 / 7 | no Accessibility permission / no saved password | ask the user to set it up |
| 8 | dialog did not close | check `passpass status` |
| 1 / 2 | error / invalid arguments | read the message |

Useful options: `--wait 30`, `--name vm` (another saved password), `--user admin` (user name in the dialog), `--button "Title"` (the button that switches from Touch ID to password in another language). `passpass status` only shows the dialog. All options: `passpass help`.

## Security

- The password is stored in the login keychain. It is never accepted as an argument, printed or logged.
- It is entered only into dialogs of Apple-signed processes: SecurityAgent and LocalAuthentication. Dialogs of regular apps, browsers and `sudo` in a terminal are not supported.
- A single run enters the password at most once.
- A dialog that asks for access to the keychain item of `passpass` itself is never confirmed.
- All attempts are logged to `~/Library/Logs/passpass.log`.

Any process with Accessibility access that can run `passpass` can confirm a system prompt on your behalf. `--expect` protects against an unexpected dialog, but not against a malicious process.

## Tests

```bash
swift test
```

## Release

Push a tag with the new version:

```bash
git tag v1.0.1 && git push origin v1.0.1
```

[The release workflow](.github/workflows/release.yml) builds, signs and notarizes `passpass-<version>.pkg`, puts it in Releases, and writes its version and checksum to [the Homebrew cask](Casks/passpass.rb) in `main`.

It needs an environment named `release` (Settings → Environments) that takes only tags `v*` and requires your approval, with these secrets:

| Secret | Value |
|---|---|
| `CERTIFICATES_P12` | The certificates Developer ID Application and Developer ID Installer with their keys, in one `.p12` file, as base64 |
| `CERTIFICATES_PASSWORD` | The password of that file |
| `ASC_KEY_P8` | The text of an App Store Connect API key (`.p8`), for notarization |
| `ASC_KEY_ID`, `ASC_ISSUER_ID` | The identifiers of that key |

## In a test VM over SSH

The login keychain is locked over SSH, so instead of `passpass` run the wrapper `/usr/local/bin/passpass-gui` (`scripts/passpass-gui`) with the same arguments. It needs passwordless `sudo`, a user logged in to a graphical session and `passpass` in `/usr/local/bin`.
