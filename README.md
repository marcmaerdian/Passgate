<img src="Assets/logo.png" alt="Passgate logo" width="96">

# Passgate

Passgate replaces the password prompt of `sudo` in the macOS terminal with a small native panel
that supports AutoFill from the Passwords app, including Touch ID.
It also works for `sudo` on Linux servers you reach over ssh: the panel appears on your Mac,
and the password travels back through the existing ssh connection.
It is a plain command line tool written in Swift, no app bundle required.

| Program | Runs on | What it does |
|---|---|---|
| `passgate-askpass` | Mac | What `SUDO_ASKPASS` points to. Shows the panel, prints the password for sudo |
| `passgate` | Mac | `askpass` (try it by hand), `agent`, `setup`, `remote install/uninstall` |
| `passgate-remote` | Linux server | What `SUDO_ASKPASS` points to on a server. Asks the Mac, falls back to the terminal |

## How it works

On the Mac, `sudo -A` starts `passgate-askpass`, which shows the panel and prints the password
for sudo. For servers:

```
Server                                     Mac
sudo -A whoami
  → passgate-remote (SUDO_ASKPASS)
  → /tmp/passgate-<user>.sock ══ ssh RemoteForward ══→ ~/.passgate/agent.sock
                                                        → launchd starts `passgate agent`
                                                        → panel with the host, AutoFill
  ← password ══════════════════════════════════════════←
  → stdout to sudo
```

- **The Mac decides which host is asking.** The agent looks up the ssh process on the other end
  of the socket (`LOCAL_PEERPID`), reads its arguments and resolves them with `ssh -G`. The
  server cannot claim to be another host. Prompt, user, command and the server's own name are
  shown, marked "from server", and never used for decisions.
- **Nothing runs on the server except when sudo starts the helper.** No daemon, no port.
- **Without the forward** (console, other ssh client, stale socket) the helper asks in the
  server's terminal, so sudo always works.
- The password exists only in memory, is never logged (not even its length) and travels only
  inside the ssh connection. Core dumps are disabled while it is in memory.

## Installation

### Homebrew (planned, not available yet)

> **`brew install` does not work yet.** The tap does not exist so far. Until it does, use
> [Build from source](#build-from-source). This section describes how it will work.

```bash
brew install marcmaerdian/tap/passgate
```

The formula comes from an own tap (the repository `homebrew-tap`), homebrew-core may follow
later. What `brew install` does:

- builds `passgate` and `passgate-askpass` from source with `swift build` and installs them into
  the Homebrew `bin` folder (`/opt/homebrew/bin` on Apple silicon),
- downloads the prebuilt static Linux helpers for x86_64 and aarch64 from the GitHub release,
  checks them against the SHA-256 in the formula, and puts them into
  `$(brew --prefix)/share/passgate/` together with their `SHA256SUMS`, where
  `passgate remote install` looks for them.

What it does **not** do: change `~/.zshrc` or `~/.ssh/config`, install the LaunchAgent, or touch
any server. Those are your files and machines. Instead, brew prints these caveats after the
install:

```
To answer sudo on this Mac with Passgate, add to ~/.zshrc:
  export SUDO_ASKPASS="$(brew --prefix)/bin/passgate-askpass"
  alias sudo='sudo -A'

For sudo on servers over ssh:
  passgate setup --host <host> --dry-run
  passgate setup --host <host>
  launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/de.marcmaerdian.passgate.agent.plist
  passgate remote install <host>

Before `brew uninstall passgate`, run `passgate remote uninstall <host>` for each server
and `passgate setup --remove`, see the README.
```

Uninstall in this order, so nothing is left pointing at a missing binary: servers first, then
the Mac setup, then the formula (details in [Uninstall](#uninstall)).

### Build from source

Requires macOS 15 or later and Swift 6.4.

```bash
swift build -c release
mkdir -p ~/.local/bin
cp "$(swift build -c release --show-bin-path)/passgate" ~/.local/bin/
cp "$(swift build -c release --show-bin-path)/passgate-askpass" ~/.local/bin/
```

Copy the binaries instead of pointing at `.build`: after `swift package clean` the path would be
gone, and every `sudo -A` would fail.

The Linux helper is one static binary per architecture, built on the Mac with the open source
Swift toolchain and the Swift Static Linux SDK (Xcode's toolchain cannot use the SDK):

```bash
# Toolchain into your home folder, without touching your shell profile
curl -O https://download.swift.org/swiftly/darwin/swiftly.pkg
installer -pkg swiftly.pkg -target CurrentUserHomeDirectory
~/.swiftly/bin/swiftly init --no-modify-profile --skip-install
~/.swiftly/bin/swiftly install 6.4.4

# SDK matching the toolchain version; checksum from swift.org/install
TOOLCHAIN=~/Library/Developer/Toolchains/swift-6.4.4-RELEASE.xctoolchain/usr/bin/swift
$TOOLCHAIN sdk install \
  https://download.swift.org/swift-6.4.4-release/static-sdk/swift-6.4.4-RELEASE/swift-6.4.4-RELEASE_static-linux-0.1.0.artifactbundle.tar.gz \
  --checksum 3360d7f1266fa76c74dd5ab91faab000486d536b3fcebea7166e36580c398e2c

# x86_64 and aarch64 into dist/, with SHA256SUMS
SWIFT=$TOOLCHAIN Scripts/build-remote.sh
```

`passgate remote install` finds the helpers in this order: `--helper-dir`, `$PASSGATE_HELPER_DIR`,
`../share/passgate` next to the `passgate` binary (Homebrew), then `dist/` in the current folder.

## Set up on your Mac

### sudo on the Mac

Add to `~/.zshrc`, with the absolute path (`SUDO_ASKPASS` cannot take arguments). From source:

```bash
export SUDO_ASKPASS="$HOME/.local/bin/passgate-askpass"
alias sudo='sudo -A'
```

With Homebrew, use `export SUDO_ASKPASS="$(brew --prefix)/bin/passgate-askpass"` instead.
Open a new terminal and try `sudo -k -A true`.

- Scripts do not use the alias; there sudo asks in the terminal as before.
- `command sudo …` bypasses the alias whenever you need to.
- Over ssh onto the Mac, or with `PASSGATE_TERMINAL=1`, Passgate asks in the terminal instead.

### sudo on servers

```bash
passgate setup --host my-server --dry-run      # see every change first
passgate setup --host my-server                # repeat --host for more hosts
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/de.marcmaerdian.passgate.agent.plist
```

`setup` creates `~/.passgate` (mode 0700), writes the LaunchAgent (pointing at the `passgate`
you run it with, or `--program`), and adds a marked block to `~/.ssh/config` (a copy is kept as
`config.passgate-backup`):

```
# >>> passgate >>>
# Added by `passgate setup`. Remove with `passgate setup --remove`.
Host my-server
    RemoteForward /tmp/passgate-%r.sock /Users/you/.passgate/agent.sock
# <<< passgate <<<
```

The forward is added only for the hosts you name, never `Host *`: a git host would reject it on
every push. The agent log is `~/Library/Logs/passgate-agent.log` (host and outcome only).
To try the agent without launchd: `passgate agent --socket ~/.passgate/agent.sock`.

Optional, `~/.config/passgate/hosts` marks production hosts with a red PRD badge in the panel
(glob patterns, matched against the alias and the resolved host name):

```
production prod-* *.prod.example.com
```

## Set up a server

```bash
passgate remote install my-server --dry-run    # prints every ssh/scp command, runs nothing
passgate remote install my-server
```

`remote install` reads `uname -m`, copies the matching helper to
`~/.local/bin/passgate-remote`, compares its SHA-256 on the server before moving it into place,
and adds this block to `~/.bashrc` (and `~/.zshrc` if present, with a backup each):

```bash
# >>> passgate >>>
if [ -x "$HOME/.local/bin/passgate-remote" ]; then
    export SUDO_ASKPASS="$HOME/.local/bin/passgate-remote"
    alias sudo='sudo -A'
fi
# <<< passgate <<<
```

Its own ssh calls use `ClearAllForwardings=yes`, so they never replace the socket of an open
session. Optional, once per server as root: let a new login replace a socket left over from a
dropped connection (without it, sudo falls back to the terminal after such a drop):

```bash
echo 'StreamLocalBindUnlink yes' | sudo tee /etc/ssh/sshd_config.d/passgate.conf
sudo systemctl reload ssh || sudo systemctl reload sshd
```

Then open a new ssh session and try `sudo -k -A whoami`.

## Uninstall

```bash
passgate remote uninstall my-server            # for every server
passgate setup --remove                        # ssh config block and LaunchAgent file
launchctl bootout gui/$(id -u)/de.marcmaerdian.passgate.agent
```

Remove the `SUDO_ASKPASS` and `alias sudo` lines from `~/.zshrc`, then
`brew uninstall passgate` (or delete the binaries from `~/.local/bin`).

## Exit codes

sudo only cares about 0 (read the password from stdout) versus anything else (give up).

| Code | Meaning |
|---|---|
| 0 | Password handed over |
| 1 | Cancelled (Escape, Cancel, window closed) |
| 2 | Timed out (60 s) |
| 3 | No graphical session and no terminal |
| 4 | Internal error |
| 5 | Mac and server speak different protocol versions |
| 64 | Usage error (`passgate` subcommands only) |

## Limits

- Whoever has root on a server can trigger a panel while you are connected, and could read a
  typed password anyway. Passgate gives a server nothing it does not get today.
- `ControlMaster` connections: the agent sees the master process, which still names the host.
- `passgate setup` does not load the LaunchAgent itself; run the `launchctl` line it prints.

## Protocol

One request and one answer per connection, at most 64 KiB per frame:
`"PG"`, version (1 byte), kind (1 byte: request, password, declined), payload length (4 bytes,
big endian), then fields as tag (1 byte), length (2 bytes), value. Unknown fields are skipped;
another version is answered with exit code 5. See `Sources/PassgateWire`.

## Releasing

1. Run `swift build` and `swift test` on the Mac; the release workflow only builds the Linux
   helpers, because the test targets need macOS.
2. Set the version in `Sources/PassgateCLI/PassgateCLI.swift`, commit, then tag and push:
   ```bash
   git tag v0.1.1
   git push origin v0.1.1
   ```
3. `.github/workflows/release.yml` then
   - checks that the tag matches the version in the code,
   - builds `passgate-remote` for x86_64 and aarch64 with the Swift Static Linux SDK
     (`Scripts/build-remote.sh` in the official `swift:6.4.4` image),
   - creates the GitHub release for the tag with both helpers and `SHA256SUMS` attached,
   - if the secret `TAP_TOKEN` exists, fills in `Support/homebrew/passgate.rb` (version, SHA-256
     of the source archive and of both helpers) and commits it as `Formula/passgate.rb` to
     `marcmaerdian/homebrew-tap`.

One-time setup for the Homebrew step:

- Create the public repository `marcmaerdian/homebrew-tap`.
- Create a fine-grained personal access token with access to that repository only and the
  permission "Contents: read and write".
- Add it to this repository as the Actions secret `TAP_TOKEN`
  (Settings → Secrets and variables → Actions).

Without the secret the workflow still publishes the release and skips the formula.

## Development

```bash
swift build
swift test
```

The panel tests open real windows and only run on request:
`PASSGATE_UI_TESTS=1 swift test --filter PasswordPanelTests`.

## License

MIT, see [LICENSE](LICENSE).
