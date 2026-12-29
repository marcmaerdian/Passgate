# Passgate

[![Release](https://img.shields.io/github/v/release/marcmaerdian/Passgate?label=release&color=orange)](https://github.com/marcmaerdian/Passgate/releases/latest)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
![Platform](https://img.shields.io/badge/platform-macOS%20%7C%20Linux%20%28server%20helper%29-lightgrey)

<img src="Assets/logo.png" alt="Passgate logo" width="140" align="right">

**sudo asks, your Mac answers – with AutoFill from the Passwords app and Touch ID.**

Passgate replaces the password prompt of `sudo` in the macOS terminal with a small native panel
that fills in your password from the Passwords app. It also works for `sudo` on Linux servers:
the panel appears on your Mac, and the password travels back through the ssh connection you
already have.

- AutoFill and Touch ID for `sudo`, instead of typing the password
- The same for Linux servers over ssh, x86_64 and aarch64, without a daemon or open port
- The Mac itself decides which server is asking; production hosts can get a red badge
- Falls back to the normal terminal prompt whenever the panel is not available
- The password is never logged or written to disk

## Set up

### Install

macOS 15 or later, Apple silicon or Intel:

```bash
brew install marcmaerdian/tap/passgate
```

### sudo on the Mac

Add to `~/.zshrc`, then open a new terminal and try `sudo -k true`:

```bash
export SUDO_ASKPASS="/opt/homebrew/bin/passgate-askpass"
alias sudo='sudo -A'
```

### sudo on servers

Once on the Mac, for the servers you name (repeat `--host` for more; `--dry-run` shows every
change first):

```bash
passgate setup --host my-server
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/de.marcmaerdian.passgate.agent.plist
```

Once per server:

```bash
passgate remote install my-server
```

Then open a new ssh session to the server and try `sudo -k whoami`.

Optional, once per server as root, so a new login can replace the socket of a dropped
connection:

```bash
echo 'StreamLocalBindUnlink yes' | sudo tee /etc/ssh/sshd_config.d/passgate.conf
sudo systemctl reload ssh || sudo systemctl reload sshd
```

## Remove

```bash
passgate remote uninstall my-server            # once per server
passgate setup --remove
launchctl bootout gui/$(id -u)/de.marcmaerdian.passgate.agent
```

Remove the two lines from `~/.zshrc`, then `brew uninstall passgate`.

How it works, building from source, exit codes, limits and releasing: [DEVELOPMENT.md](DEVELOPMENT.md).

## License

MIT, see [LICENSE](LICENSE).
