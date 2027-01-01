//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import ArgumentParser
import Foundation
import PassgateCore

/// `passgate setup`: prepares the Mac for sudo on servers.
///
/// Writes the LaunchAgent and a marked block in `~/.ssh/config`, both removable with
/// `--remove`. It does not load the LaunchAgent and never touches a server; it prints those
/// steps instead.
struct SetupCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "setup",
        abstract: "Set up the Mac for sudo on servers: LaunchAgent and ssh RemoteForward.",
        discussion: """
            Writes ~/Library/LaunchAgents/\(SetupFiles.agentLabel).plist and a marked block in \
            ~/.ssh/config that forwards the agent socket to the given hosts. Run with --dry-run \
            first to see every change. Undo with --remove.
            """
    )

    @Option(name: .customLong("host"), help: "Host pattern from ~/.ssh/config to forward the agent to. Repeat for more.")
    var hosts: [String] = []

    @Option(help: "Absolute path of the passgate binary the LaunchAgent starts. Default: this binary.")
    var program: String?

    @Flag(help: "Show what would change, change nothing.")
    var dryRun = false

    @Flag(help: "Remove the LaunchAgent and the ssh config block again.")
    var remove = false

    /// For `passgate add` and `remove`, which print their own one-line steps. Warnings still show.
    @Flag(help: .hidden)
    var quiet = false

    private func say(_ line: String) {
        if !quiet { print(line) }
    }

    func validate() throws {
        if !remove && hosts.isEmpty {
            throw ValidationError("Name at least one host: --host <pattern>. `Host *` is not used on purpose.")
        }
        if hosts.contains(where: { $0.contains(where: \.isWhitespace) }) {
            throw ValidationError("Pass one pattern per --host.")
        }
    }

    func run() throws {
        let home = SetupFiles.home(environment: ProcessInfo.processInfo.environment)
        let runner = CommandRunner(dryRun: dryRun)
        let socketFolder = home.appending(path: SetupFiles.socketFolder)
        let socketPath = socketFolder.appending(path: SetupFiles.socketName).path(percentEncoded: false)
        let plist = home.appending(path: "Library/LaunchAgents/\(SetupFiles.agentLabel).plist")
        let sshFolder = home.appending(path: ".ssh")
        let sshConfig = SetupFiles.followingLink(sshFolder.appending(path: "config"))
        if dryRun { say("Dry run, nothing is changed.\n") }

        if remove {
            try removeAll(plist: plist, sshConfig: sshConfig, runner: runner)
            return
        }

        // 1. Private socket folder.
        say("1. Socket folder \(socketFolder.path(percentEncoded: false)) (mode 0700)")
        if !dryRun {
            try FileManager.default.createDirectory(at: socketFolder, withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: socketFolder.path(percentEncoded: false))
        }

        // 2. LaunchAgent.
        let programPath = try resolvedProgram()
        say("2. LaunchAgent")
        let log = home.appending(path: "Library/Logs/passgate-agent.log").path(percentEncoded: false)
        try runner.write(
            SetupFiles.launchAgentPlist(program: programPath, socketPath: socketPath, logPath: log),
            to: plist
        )

        // 3. ssh config block.
        say("3. ~/.ssh/config")
        if sshConfig != sshFolder.appending(path: "config") {
            say("  is a link, editing \(sshConfig.path(percentEncoded: false))")
        }
        try createSSHFolderIfMissing(sshFolder)
        let current = (try? String(contentsOf: sshConfig, encoding: .utf8)) ?? ""
        let body = SetupFiles.sshConfigBlock(hosts: hosts, macSocketPath: socketPath)
        let updated = MarkedBlock.insert(body, into: current)
        if updated == current {
            say("  already up to date")
        } else {
            try backup(sshConfig, runner: runner)
            try runner.write(updated, to: sshConfig, mode: 0o600, preview: MarkedBlock.insert(body, into: ""))
        }
        warnAboutForwarding(config: updated, socketPath: socketPath)

        say("""

            Next steps (run them yourself):
              launchctl bootout gui/$(id -u)/\(SetupFiles.agentLabel) 2>/dev/null
              launchctl bootstrap gui/$(id -u) \(plist.path(percentEncoded: false))
              passgate remote install <host>

            \(SetupFiles.sshdConfigHint)
            """)
    }

    /// `~/.ssh` with mode 0700 if it does not exist yet; an existing folder is left as it is.
    private func createSSHFolderIfMissing(_ folder: URL) throws {
        guard !FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else { return }
        if dryRun {
            say("  would create \(folder.path(percentEncoded: false)) (mode 0700)")
            return
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        say("  created \(folder.path(percentEncoded: false)) (mode 0700)")
    }

    /// Asks `ssh -G` about every pattern, against the config as it is (or would be) written.
    /// Only warns: the config may be meant for a later setup, and ssh is the final judge anyway.
    private func warnAboutForwarding(config: String, socketPath: String) {
        let checkFile = FileManager.default.temporaryDirectory
            .appending(path: "passgate-ssh-config-\(ProcessInfo.processInfo.processIdentifier)")
        guard (try? Data(config.utf8).write(to: checkFile, options: .atomic)) != nil else { return }
        defer { try? FileManager.default.removeItem(at: checkFile) }
        for pattern in hosts {
            let name = SSHConfigCheck.example(for: pattern)
            guard let dump = SSHConfigCheck.configDump(name: name, configFile: checkFile) else {
                print("  warning: `ssh -G \(name)` failed, could not check the forward for \(pattern)")
                continue
            }
            for finding in SSHConfigCheck.findings(pattern: pattern, dump: dump, macSocketPath: socketPath) {
                print("  warning: \(finding.message)")
            }
        }
    }

    private func removeAll(plist: URL, sshConfig: URL, runner: CommandRunner) throws {
        say("1. ~/.ssh/config")
        if let current = try? String(contentsOf: sshConfig, encoding: .utf8), MarkedBlock.contains(current) {
            try backup(sshConfig, runner: runner)
            try runner.write(MarkedBlock.remove(from: current), to: sshConfig, mode: 0o600, preview: "(the passgate block removed, nothing else)")
        } else {
            say("  no passgate block")
        }

        say("2. LaunchAgent")
        say("  first run: launchctl bootout gui/$(id -u)/\(SetupFiles.agentLabel)")
        if FileManager.default.fileExists(atPath: plist.path(percentEncoded: false)) {
            if dryRun {
                say("  would delete \(plist.path(percentEncoded: false))")
            } else {
                try FileManager.default.removeItem(at: plist)
                say("  deleted \(plist.path(percentEncoded: false))")
            }
        } else {
            say("  not installed")
        }
    }

    /// `<file>.passgate-backup`, so a hand-edited config can always be restored.
    private func backup(_ file: URL, runner: CommandRunner) throws {
        guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return }
        let copy = file.appendingPathExtension("passgate-backup")
        if dryRun {
            say("  would back up to \(copy.path(percentEncoded: false))")
            return
        }
        try? FileManager.default.removeItem(at: copy)
        try FileManager.default.copyItem(at: file, to: copy)
    }

    /// The binary launchd starts: given, or this one, with links resolved.
    private func resolvedProgram() throws -> String {
        if let program {
            guard program.hasPrefix("/") else { throw ValidationError("--program must be an absolute path.") }
            return program
        }
        guard let url = HelperLocation.runningExecutable() else {
            throw ValidationError("Cannot tell where this binary lives, pass --program.")
        }
        let path = HelperLocation.stableProgramPath(url.path(percentEncoded: false))
        if path.contains("/.build/") {
            say("  note: this binary is inside .build; copy it to ~/.local/bin and pass --program")
        }
        return path
    }
}
