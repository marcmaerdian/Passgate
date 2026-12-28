<img src="Assets/logo.png" alt="Passgate logo" width="96">

# Passgate

Passgate replaces the password prompt of `sudo` in the macOS terminal with a small native panel
that supports AutoFill from the Passwords app, including Touch ID.
It is a plain command line tool written in Swift, no app bundle required.

## Build

Requires macOS 15 or later and Swift 6.

```bash
swift build -c release
swift test
```
