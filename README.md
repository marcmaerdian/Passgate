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
- Optional per server: remember the password, then only Touch ID is needed
- Falls back to the normal terminal prompt whenever the panel is not available
- The password is never logged, and never written to disk in the clear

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

One command per server. It connects first, shows what it will change on your Mac and on the
server, and asks once (`--dry-run` only shows it):

```bash
passgate add my-server
```

At the end, `add` offers one step that needs root on the server (your sudo password there,
typed once): `StreamLocalBindUnlink yes` in `/etc/ssh/sshd_config.d/passgate.conf`. It lets a
new login take over the socket a dropped ssh session leaves behind. Without it, sudo asks in
the terminal after such a drop, and `passgate-remote` tells you how to clear it.

Then open a new ssh session to the server and try `sudo -k whoami`.

### Remember a server's password

Tick "Remember for … · Touch ID" in the panel. Once sudo has accepted the password, the next
request from that server only asks for your fingerprint. Production hosts are never ticked by
default. A saved password sudo rejects is deleted at once.

```bash
passgate remembered            # which servers have a saved password
passgate forget my-server      # or: passgate forget --all
```

## Remove

```bash
passgate remove my-server                      # once per server
```

After the last server the LaunchAgent is removed as well. `passgate forget --all` deletes the
saved passwords. Then remove the two lines from
`~/.zshrc` and run `brew uninstall passgate`. Forgot a server? The hosts are listed on the
`Host` line of the `# >>> passgate >>>` block in `~/.ssh/config`.

How it works, building from source, exit codes, limits and releasing: [DEVELOPMENT.md](DEVELOPMENT.md).

## License

MIT, see [LICENSE](LICENSE).
