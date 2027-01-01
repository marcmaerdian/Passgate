# Developing Passgate

Everything beyond installing and using Passgate; for that, see the [README](README.md).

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

## Details of the Mac setup

- `SUDO_ASKPASS` needs an absolute path and cannot take arguments. From source:
  `export SUDO_ASKPASS="$HOME/.local/bin/passgate-askpass"`; Homebrew on Intel Macs uses
  `/usr/local/bin/passgate-askpass`.
- Scripts do not use the alias; there sudo asks in the terminal as before. `command sudo …`
  bypasses the alias whenever you need to.
- Over ssh onto the Mac, or with `PASSGATE_TERMINAL=1`, Passgate asks in the terminal instead.
- `brew install --HEAD marcmaerdian/tap/passgate` builds the Mac programs from the latest source;
  that needs Xcode with Swift 6.4. A normal `brew install` downloads prebuilt universal binaries
  and the static Linux helpers (into `$(brew --prefix)/share/passgate`), checked against the
  SHA-256 in the formula. brew changes none of your files and no server.

### Lower-level commands

`passgate add <host>` and `passgate remove <host>` combine these, which still work on their own:

| Command | What it does |
|---|---|
| `passgate setup --host <pattern>…` | Socket folder, LaunchAgent file and the ssh config block, for all hosts at once |
| `passgate setup --remove` | Removes the ssh config block and the LaunchAgent file |
| `launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/de.marcmaerdian.passgate.agent.plist` | Loads the agent (`add` does this when it is not loaded, and reloads it after a plist change) |
| `launchctl bootout gui/$(id -u)/de.marcmaerdian.passgate.agent` | Unloads it (`remove` does this after the last host) |
| `passgate remote install <host>` | Helper and shell block on one server |
| `passgate remote uninstall <host>` | Removes both again |

`add` also sets `StreamLocalBindUnlink yes` on the server after asking (`ssh -t host sudo sh -c
…`, which writes `/etc/ssh/sshd_config.d/passgate.conf`, runs `sshd -t` and reloads sshd; a
configuration sshd rejects is removed again). It skips the step when the setting is already
there, or when sshd reads no `sshd_config.d`; `--skip-sshd` leaves sshd alone. `remove` offers
to delete the file again, default no.

When `passgate-remote` finds its own socket but nobody listens (`ECONNREFUSED`: left over from a
dropped session whose socket the new login could not replace), it removes the file, says so on
stderr, and asks in the terminal; the next login works again.

`add` and `remove` accept `--dry-run`, `--yes` (no question) and `--program`; `remove --mac-only`
is for a server that is gone. In tests, `$PASSGATE_SSH` and `$PASSGATE_SCP` replace ssh and scp
with stand-ins that act on a local folder, and with `$PASSGATE_HOME` set nothing is loaded into
launchd.

### What `passgate setup` changes

`setup` creates `~/.passgate` (mode 0700), writes the LaunchAgent (pointing at the `passgate`
you run it with, or `--program`; for Homebrew the stable `<prefix>/opt/passgate/bin/passgate`,
which survives upgrades, not the versioned Cellar path), and adds a marked block to `~/.ssh/config` (a copy is kept as
`config.passgate-backup`). A missing `~/.ssh` is created with mode 0700; if `~/.ssh/config` is a
link (dotfiles), the file it points to is edited and the link stays:

```
# >>> passgate >>>
# Added by Passgate. Remove a host with `passgate remove <host>`.
Host my-server
    RemoteForward /tmp/passgate-%r.sock /Users/you/.passgate/agent.sock
# <<< passgate <<<
```

Afterwards `setup` asks `ssh -G` whether the forward really applies, and warns if it does not
(for example `ClearAllForwardings yes` further up) or if no `Host` entry knows the name. ssh
matches what you type after `ssh`, not the `HostName`.

The forward is added only for the hosts you name, never `Host *`: a git host would reject it on
every push. The agent log is `~/Library/Logs/passgate-agent.log` (host and outcome only).
To try the agent without launchd: `passgate agent --socket ~/.passgate/agent.sock`.

Optional, `~/.config/passgate/hosts` marks production hosts with a red PRD badge in the panel
(glob patterns, matched against the alias and the resolved host name):

```
production prod-* *.prod.example.com
```

### What `passgate remote install` changes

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
session. Without `StreamLocalBindUnlink yes` in the server's sshd config, a socket left over from
a dropped connection blocks the forward of the next login, and sudo asks in the terminal.

## Build from source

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

## Tests

```bash
swift build
swift test
```

The panel tests open real windows and only run on request:
`PASSGATE_UI_TESTS=1 swift test --filter 'PasswordPanelTests|RememberPanelTests'`. With
`PASSGATE_RENDER_DIR=<folder>` as well, the remember tests write every panel state as a PNG,
in light and dark.

`PASSGATE_HOME=<folder>` makes `passgate setup` use that folder instead of your home, to try
real (not dry) runs without touching your own files:
`PASSGATE_HOME=$(mktemp -d) passgate setup --host web --program /usr/bin/true`.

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

## Remembered passwords

Only for requests from a server the Mac identified itself (`ssh -G`), keyed by user, host name
and port as the Mac resolves them, never by a name the server sends.

- **Sealing.** Each password gets its own P-256 key in the Secure Enclave, created with
  `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` and `.biometryCurrentSet`: Touch ID with the
  fingerprints enrolled right now, no passcode fallback. A one-time key agrees on a secret
  with it, HKDF-SHA256 derives an AES-GCM key, and the canonical `user@host:port` is
  authenticated with the ciphertext. Sealing needs no fingerprint, opening does.
- **Storage.** `~/.passgate/remembered/<sha256 of the login>.json`, folder 0700, files 0600:
  the wrapped Secure Enclave key (useless on another Mac), the ciphertext and dates. No
  keychain, so no entitlement and no signed app bundle is needed; the Homebrew binaries work
  as they are.
- **Touch ID.** `LAContext` with `touchIDAuthenticationAllowableReuseDuration = 0`, so every
  request asks again; the system dialog names the host, and "(production)" for PRD hosts.
- **Accepted or not.** A typed password is saved unconfirmed and only offered with Touch ID
  once sudo took it: when the next request is a new sudo (attempt 1), or comes later than
  `RememberPlan.retryWindow` (60 s). A retry within that window means sudo rejected it, and it
  is deleted, a typed one silently, a saved one with a red notice in the panel. If the
  fingerprints change, the key no longer opens; Passgate deletes the file and asks again.
- **Not for the Mac itself.** `sudo` on the Mac keeps using AutoFill from the Passwords app.

The keychain layer sits behind `SecretSealer`; the tests use a fake, plus one test against the
real Secure Enclave that seals and checks that nothing opens without Touch ID.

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

1. Set the version in `Sources/PassgateCLI/PassgateCLI.swift`, commit and push, then tag:
   ```bash
   git tag v0.1.7
   git push origin v0.1.7
   ```
2. `.github/workflows/release.yml` then
   - checks that the tag matches the version in the code,
   - runs `swift test` and builds `passgate` and `passgate-askpass` as universal binaries
     (`Scripts/build-macos.sh` on the `macos-26` runner, Swift 6.4.4 installed with swiftly),
   - builds `passgate-remote` for x86_64 and aarch64 with the Swift Static Linux SDK
     (`Scripts/build-remote.sh` in the official `swift:6.4.4` image),
   - creates the GitHub release for the tag with `passgate-macos-universal.tar.gz`, both Linux
     helpers and `SHA256SUMS` attached,
   - if the secret `TAP_TOKEN` exists, fills in `Support/homebrew/passgate.rb` (version and the
     SHA-256 of the three files) and commits it as `Formula/passgate.rb` to
     `marcmaerdian/homebrew-tap`. A new, empty tap gets its `main` branch and a README.

One-time setup for the Homebrew step:

- Create the public repository `marcmaerdian/homebrew-tap` (it may stay empty).
- Create a fine-grained personal access token with access to that repository only and the
  permission "Contents: read and write".
- Add it to this repository as the Actions secret `TAP_TOKEN`
  (Settings → Secrets and variables → Actions).

Without the secret the workflow still publishes the release and skips the formula.
