//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import ArgumentParser
import Foundation
import PassgateCore

/// `passgate add <host>`: everything for sudo on one server, in one command.
///
/// Runs `setup` for the host (merged with the hosts already in the passgate block), loads the
/// LaunchAgent, and runs `remote install`. It connects first, shows what will change and asks
/// once; nothing is changed before the answer.
struct AddCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "add",
        abstract: "Set up sudo with Passgate on a server: this Mac and the server, in one go."
    )

    @OptionGroup var options: ServerCommandOptions

    func run() throws {
        let mac = MacState.current()
        let host = options.host
        let resolved = SSHLogin.resolve(host)

        // Read-only, so a broken login fails before anything is changed.
        let facts: (machine: String, distribution: String?)
        do {
            facts = try options.connect()
        } catch {
            print("✗ could not connect to \(host): \(error)")
            print("Nothing was changed. Fix the ssh login, then run passgate add \(host) again.")
            throw ExitCode.failure
        }
        guard let architecture = HelperArchitecture(unameMachine: facts.machine) else {
            print("✗ \(host) runs on \(facts.machine); Passgate has helpers for x86_64 and aarch64 only.")
            throw ExitCode.failure
        }

        let hosts = ForwardedHosts.adding(host, to: mac.hosts)
        print("Passgate will set up sudo on \(host)\(resolved.map { " (\($0))" } ?? "").\n")
        print(ChangePlan.section("On this Mac", [
            .init("~/.ssh/config", mac.hosts.contains(host)
                ? "\(host) is already in the passgate block"
                : "add \(host) to the passgate block (backup first)"),
            .init("LaunchAgent", mac.agentLoaded
                ? "agent already running"
                : "install and start \(SetupFiles.agentLabel)"),
        ]))
        print(ChangePlan.section("On \(host)", [
            .init("~/.local/bin", "copy passgate-remote (linux \(architecture.rawValue), checksum verified)"),
            .init("~/.bashrc", "add SUDO_ASKPASS and alias sudo='sudo -A' (backup first)"),
        ]))
        print("")
        guard try options.confirm() else { return }

        // This Mac.
        let setup = try SetupCommand.parse(
            hosts.flatMap { ["--host", $0] } + options.programArguments + options.passThrough
        )
        try setup.run()
        options.done("ssh config updated")
        try Launchd.start(
            plistChanged: MacState.current().plistContent != mac.plistContent, wasLoaded: mac.agentLoaded,
            runner: options.runner, done: options.done
        )

        // The server.
        print("✓ connected to \(host) (\(architecture.rawValue)\(facts.distribution.map { ", \($0)" } ?? ""))")
        let install = try RemoteInstallCommand.parse([host, "--arch", architecture.rawValue] + options.passThrough)
        do {
            try install.run()
        } catch {
            print("✗ setting up \(host) failed: \(error)")
            print("This Mac is set up. Fix the problem, then run passgate add \(host) again.")
            throw ExitCode.failure
        }
        options.done("helper copied and verified")
        options.done("shell set up")
        if options.dryRun {
            print("\nDry run finished, nothing was changed.")
            return
        }
        print("""

            Done. Open a new ssh session and try:
              ssh \(host)
              sudo -k whoami
            """)
    }
}

/// `passgate remove <host>`: undoes `passgate add` for one server.
struct RemoveCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "remove",
        abstract: "Remove Passgate from a server and the server from this Mac's setup."
    )

    @OptionGroup var options: ServerCommandOptions

    @Flag(help: "Only change this Mac, for a server that is gone or unreachable.")
    var macOnly = false

    func run() throws {
        let mac = MacState.current()
        let host = options.host
        let remaining = ForwardedHosts.removing(host, from: mac.hosts)
        let last = remaining.isEmpty

        if !macOnly {
            do {
                _ = try options.connect()
            } catch {
                print("✗ could not connect to \(host): \(error)")
                print("Nothing was changed. Fix the ssh login and run passgate remove \(host) again,")
                print("or, if the server is gone: passgate remove \(host) --mac-only")
                throw ExitCode.failure
            }
        }

        print("Passgate will remove sudo support for \(host).\n")
        if !macOnly {
            print(ChangePlan.section("On \(host)", [
                .init("~/.local/bin", "remove passgate-remote"),
                .init("~/.bashrc", "remove the passgate block (backup first)"),
            ]))
        }
        print(ChangePlan.section("On this Mac", [
            .init("~/.ssh/config", mac.hosts.contains(host)
                ? (last ? "remove the passgate block (backup first)" : "remove \(host) from the passgate block (backup first)")
                : "\(host) is not in the passgate block"),
            .init("LaunchAgent", last ? "stop and remove \(SetupFiles.agentLabel)" : "keep running for \(remaining.joined(separator: ", "))"),
        ]))
        print("")
        guard try options.confirm() else { return }

        if !macOnly {
            let uninstall = try RemoteUninstallCommand.parse([host] + options.passThrough)
            do {
                try uninstall.run()
            } catch {
                print("✗ removing Passgate from \(host) failed: \(error)")
                print("This Mac was not changed. Fix the problem, then run passgate remove \(host) again.")
                throw ExitCode.failure
            }
            options.done("\(host) cleaned up")
        }

        if last {
            try Launchd.stop(runner: options.runner, done: options.done)
            let setup = try SetupCommand.parse(["--remove"] + options.passThrough)
            try setup.run()
            options.done("ssh config block and LaunchAgent removed")
        } else if mac.hosts.contains(host) {
            let setup = try SetupCommand.parse(
                remaining.flatMap { ["--host", $0] } + options.programArguments + options.passThrough
            )
            try setup.run()
            options.done("\(host) removed from the ssh config")
        }
        print(options.dryRun ? "\nDry run finished, nothing was changed." : "\nDone.")
    }
}

/// What `add` and `remove` share.
struct ServerCommandOptions: ParsableArguments {
    @Argument(help: "The server, as you type it after `ssh`.")
    var host: String

    @Flag(name: .shortAndLong, help: "Do not ask before changing anything.")
    var yes = false

    @Flag(help: "Show the plan and every command, change nothing.")
    var dryRun = false

    @Option(help: "Absolute path of the passgate binary the LaunchAgent starts. Default: this binary.")
    var program: String?

    func validate() throws {
        if host.contains(where: \.isWhitespace) || host.contains("*") || host.contains("?") {
            throw ValidationError("Name one server, as you type it after `ssh` (no patterns).")
        }
    }

    var runner: CommandRunner { CommandRunner(dryRun: dryRun) }

    /// One finished step; in a dry run nothing happened, so it says so.
    func done(_ step: String) {
        print(dryRun ? "- \(step) (dry run, not done)" : "✓ \(step)")
    }
    var programArguments: [String] { program.map { ["--program", $0] } ?? [] }
    /// Options handed to the lower-level commands: quiet, and the dry run.
    var passThrough: [String] { ["--quiet"] + (dryRun ? ["--dry-run"] : []) }

    /// One ssh call that changes nothing: architecture and distribution.
    func connect() throws -> (machine: String, distribution: String?) {
        let output: String
        do {
            output = try CommandRunner(dryRun: false).run(
                CommandRunner.ssh, ["-o", "ClearAllForwardings=yes", "-o", "BatchMode=no", host, ServerFacts.command]
            )
        } catch let failure as CommandRunner.Failure {
            // ssh has already printed its own reason on stderr, above this line.
            throw CommandRunner.Failure(description: failure.exitCode == 255 ? "ssh failed, see above" : failure.description)
        }
        guard let facts = ServerFacts.parse(output) else {
            let lines = MarkedBlock.lines(of: output).filter { !$0.isEmpty }
            let shown = (lines.count >= 2 ? lines[lines.count - 2] : lines.last) ?? "no output"
            return (shown, nil)
        }
        return facts
    }

    /// Asks once; a dry run and --yes do not ask. No terminal and no --yes means no.
    func confirm() throws -> Bool {
        if dryRun {
            print("Dry run: nothing is changed. The commands would be:")
            return true
        }
        if yes { return true }
        print("Continue? [y/N] ", terminator: "")
        fflush(stdout)
        guard ChangePlan.isYes(readLine()) else {
            print("Cancelled, nothing was changed.")
            throw ExitCode.failure
        }
        return true
    }
}

/// The Mac side as it is right now.
struct MacState {
    let hosts: [String]
    let plistContent: String?
    let agentLoaded: Bool

    static var home: URL { SetupFiles.home(environment: ProcessInfo.processInfo.environment) }
    static var plist: URL { home.appending(path: "Library/LaunchAgents/\(SetupFiles.agentLabel).plist") }

    static func current() -> MacState {
        let config = SetupFiles.followingLink(home.appending(path: ".ssh/config"))
        let text = (try? String(contentsOf: config, encoding: .utf8)) ?? ""
        return MacState(
            hosts: ForwardedHosts.read(from: text),
            plistContent: try? String(contentsOf: plist, encoding: .utf8),
            agentLoaded: Launchd.isLoaded()
        )
    }
}

/// Loading and unloading the LaunchAgent with launchctl.
enum Launchd {
    static var domain: String { "gui/\(getuid())" }
    static var service: String { "\(domain)/\(SetupFiles.agentLabel)" }

    /// `PASSGATE_HOME` points `setup` at a test folder; launchd must not load that plist.
    static var isTestHome: Bool { !(ProcessInfo.processInfo.environment["PASSGATE_HOME"] ?? "").isEmpty }

    static func isLoaded() -> Bool {
        guard !isTestHome else { return false }
        let process = Process()
        process.executableURL = URL(filePath: "/bin/launchctl")
        process.arguments = ["print", service]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    /// Loads the agent; reloads it if its plist changed. launchd starts it on the first request.
    static func start(plistChanged: Bool, wasLoaded: Bool, runner: CommandRunner, done: (String) -> Void) throws {
        guard !isTestHome else {
            done("agent start skipped (PASSGATE_HOME is set)")
            return
        }
        if wasLoaded && !plistChanged {
            done("agent already running")
            return
        }
        if wasLoaded {
            try runner.run("/bin/launchctl", ["bootout", service])
        }
        try runner.run("/bin/launchctl", ["bootstrap", domain, MacState.plist.path(percentEncoded: false)])
        done("agent started")
    }

    static func stop(runner: CommandRunner, done: (String) -> Void) throws {
        guard !isTestHome else {
            done("agent stop skipped (PASSGATE_HOME is set)")
            return
        }
        guard isLoaded() else { return }
        try runner.run("/bin/launchctl", ["bootout", service])
        done("agent stopped")
    }
}

/// `user@hostname` for the header, as the Mac's ssh resolves the host.
enum SSHLogin {
    static func resolve(_ host: String) -> String? {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/ssh")
        let config = MacState.home.appending(path: ".ssh/config").path(percentEncoded: false)
        process.arguments = Launchd.isTestHome ? ["-G", "-F", config, "--", host] : ["-G", "--", host]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0,
              let resolved = SSHHost.parseConfigDump(String(decoding: data, as: UTF8.self), destination: host)
        else { return nil }
        return resolved.user.map { "\($0)@\(resolved.hostname)" } ?? resolved.hostname
    }
}
