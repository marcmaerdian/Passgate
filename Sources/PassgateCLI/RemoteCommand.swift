//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import ArgumentParser
import CryptoKit
import Foundation
import PassgateCore

/// `passgate remote install|uninstall <host>`: puts the helper on a server, or takes it away.
struct RemoteCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "remote",
        abstract: "Install or remove the sudo helper on a server.",
        subcommands: [RemoteInstallCommand.self, RemoteUninstallCommand.self]
    )
}

/// Options both subcommands share.
struct RemoteOptions: ParsableArguments {
    @Argument(help: "The ssh host, as you type it after `ssh`.")
    var host: String

    @Flag(help: "Print every command, run nothing (not even ssh).")
    var dryRun = false

    /// For `passgate add` and `remove`, which print their own one-line steps.
    @Flag(help: .hidden)
    var quiet = false

    func say(_ line: String) {
        if !quiet { print(line) }
    }

    /// Every ssh and scp call clears forwardings: the RemoteForward from `passgate setup` would
    /// otherwise replace the socket of an open interactive session on the server.
    var sshOptions: [String] { ["-o", "ClearAllForwardings=yes", "-o", "BatchMode=no"] }

    @discardableResult
    func ssh(_ runner: CommandRunner, _ command: String, input: Data? = nil, dryRunOutput: String = "") throws -> String {
        try runner.run(CommandRunner.ssh, sshOptions + [host, command], input: input, dryRunOutput: dryRunOutput)
    }

    /// The content of a file on the server; see `RemoteOutput` for why it is fenced.
    func readRemoteFile(_ runner: CommandRunner, _ file: String) throws -> String {
        let output = try ssh(
            runner, RemoteOutput.catCommand(file),
            dryRunOutput: "\(RemoteOutput.fileBegin)\n\n\(RemoteOutput.fileEnd)\n"
        )
        guard let content = RemoteOutput.fileContent(output) else {
            throw CommandRunner.Failure(description: "could not read \(file) on the server, nothing changed")
        }
        return content
    }

    /// Adds or removes the shell block in the server's rc files: `.bashrc` always, `.zshrc` if
    /// it exists. Read here, changed with `MarkedBlock`, written back in place with a backup.
    func updateShellFiles(_ runner: CommandRunner, install: Bool) throws {
        for file in [".bashrc", ".zshrc"] {
            let exists = RemoteOutput.exists(
                try ssh(runner, RemoteOutput.existsCommand(file), dryRunOutput: RemoteOutput.fileExists)
            )
            guard exists || (install && file == ".bashrc") else { continue }

            let current = exists ? try readRemoteFile(runner, file) : ""
            let updated = install
                ? MarkedBlock.insert(SetupFiles.remoteShellBlock, into: current)
                : MarkedBlock.remove(from: current)
            if updated == current && !runner.dryRun {
                say("  \(file): already up to date")
                continue
            }
            // `cat >` keeps the file's owner and mode; the copy is the way back.
            try ssh(
                runner,
                "cp -p \(file) \(file).passgate-backup 2>/dev/null; cat > \(file)",
                input: Data(updated.utf8)
            )
            say("  \(file): \(install ? "block added" : "block removed")")
        }
    }
}

struct RemoteInstallCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "install",
        abstract: "Copy passgate-remote to a server, check its checksum, add the shell block.",
        discussion: """
            Picks the binary for the server's architecture (uname -m) from the helper folder: \
            --helper-dir, else $PASSGATE_HELPER_DIR, else ../share/passgate next to this binary, \
            else ./dist (written by Scripts/build-remote.sh).
            """
    )

    @OptionGroup var options: RemoteOptions

    @Option(help: "Skip `uname -m` and use this architecture: x86_64 or aarch64.")
    var arch: String?

    @Option(help: "Folder with passgate-remote-linux-<arch> binaries.")
    var helperDir: String?

    func run() throws {
        let runner = CommandRunner(dryRun: options.dryRun)
        if options.dryRun { options.say("Dry run, nothing is changed.\n") }

        // 1. Architecture.
        options.say("1. Architecture of \(options.host)")
        let machine = try arch ?? options.ssh(runner, "uname -m", dryRunOutput: "x86_64")
        guard let architecture = HelperArchitecture(unameMachine: machine) else {
            throw CommandRunner.Failure(description: "no helper for architecture '\(machine.trimmingCharacters(in: .whitespacesAndNewlines))'")
        }
        options.say("  \(architecture.rawValue)")

        // 2. Local binary and its checksum.
        let binary = helperFolder().appending(path: architecture.fileName)
        options.say("2. Helper \(binary.path(percentEncoded: false))")
        let localHash: String
        if let data = FileManager.default.contents(atPath: binary.path(percentEncoded: false)) {
            localHash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            options.say("  sha256 \(localHash)")
        } else if options.dryRun {
            localHash = String(repeating: "0", count: 64)
            options.say("  missing (build it with Scripts/build-remote.sh)")
        } else {
            throw CommandRunner.Failure(description: "\(binary.path(percentEncoded: false)) not found, run Scripts/build-remote.sh")
        }

        // 3. Copy next to the target, check, then move into place.
        options.say("3. Copy and verify")
        let target = SetupFiles.remoteHelperPath
        let staging = target + ".new"
        try options.ssh(runner, "mkdir -p .local/bin")
        try runner.run(CommandRunner.scp, ["-q"] + options.sshOptions + [binary.path(percentEncoded: false), "\(options.host):\(staging)"])
        let remoteLine = try options.ssh(runner, "sha256sum \(staging)", dryRunOutput: localHash + "  " + staging)
        guard RemoteOutput.sha256(remoteLine, path: staging) == localHash else {
            _ = try? options.ssh(runner, "rm -f \(staging)")
            throw CommandRunner.Failure(description: "checksum on the server does not match, nothing installed")
        }
        try options.ssh(runner, "chmod 755 \(staging) && mv -f \(staging) \(target)")
        options.say("  ~/\(target) installed and verified")

        // 4. Shell block.
        options.say("4. Shell setup")
        try options.updateShellFiles(runner, install: true)

        options.say("""

            Done. Open a new ssh session to \(options.host) and try: sudo -k -A true

            \(SetupFiles.sshdConfigHint)
            """)
    }

    private func helperFolder() -> URL {
        HelperLocation.folder(
            explicit: helperDir,
            environment: ProcessInfo.processInfo.environment["PASSGATE_HELPER_DIR"],
            executable: HelperLocation.runningExecutable(),
            currentDirectory: URL(filePath: FileManager.default.currentDirectoryPath),
            exists: { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) }
        )
    }
}

struct RemoteUninstallCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "uninstall",
        abstract: "Remove the shell block and passgate-remote from a server."
    )

    @OptionGroup var options: RemoteOptions

    func run() throws {
        let runner = CommandRunner(dryRun: options.dryRun)
        if options.dryRun { options.say("Dry run, nothing is changed.\n") }

        options.say("1. Shell setup on \(options.host)")
        try options.updateShellFiles(runner, install: false)

        options.say("2. Helper")
        try options.ssh(runner, "rm -f \(SetupFiles.remoteHelperPath) \(SetupFiles.remoteHelperPath).new")
        options.say("  removed ~/\(SetupFiles.remoteHelperPath)")
        options.say("\nThe sshd option (if you set it) stays; remove /etc/ssh/sshd_config.d/passgate.conf as root if you want.")
    }
}
