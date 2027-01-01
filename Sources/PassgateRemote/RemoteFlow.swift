//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import PassgateWire

/// One run of `passgate-remote`, from sudo's prompt to the exit code.
///
/// 1. Ask the Mac through the forwarded socket.
/// 2. Nobody there, or the Mac has no screen: ask in this terminal, so sudo always works.
/// 3. Password: one line on stdout for sudo, then exit 0. Anything else: exit with its code.
public enum RemoteFlow {
    /// What to do after asking the Mac. Separate from the I/O, so the rules are testable.
    public enum Step: Equatable {
        case handOver
        case askTerminal
        case exit(PassgateExit)
    }

    public static func step(after result: AgentClient.Result) -> Step {
        switch result {
        case .reply(.password): .handOver
        // The Mac is reachable but cannot show a panel (no GUI session): ask here instead.
        case .reply(.declined(.noSession)): .askTerminal
        case .reply(.declined(let exit)): .exit(exit)
        // A request is never an answer.
        case .reply(.request): .exit(.internalError)
        case .unreachable: .askTerminal
        // Nobody behind our socket: tell why, then ask here.
        case .stale: .askTerminal
        // The panel was open and nobody answered. Asking again here would surprise.
        case .timedOut: .exit(.timedOut)
        // Something answered that is not a working agent; the terminal still works.
        case .broken: .askTerminal
        }
    }

    /// - Parameter prompt: sudo's prompt, the helper's only argument.
    public static func run(prompt: String?) -> PassgateExit {
        FileDescriptorIO.disableCoreDumps()
        // A closed pipe (sudo gone) must give an error on write, not kill the helper silently.
        signal(SIGPIPE, SIG_IGN)

        let user = LibC.userName()
        let parent = ParentProcess.current()
        let attempt = parent.flatMap { parent in
            AttemptStore.defaultDirectory().map { AttemptStore(directory: $0).nextAttempt(for: parent) }
        } ?? 1

        if let path = AgentClient.defaultSocketPath(user: user) {
            let request = WireRequest(
                prompt: prompt,
                user: user,
                command: parent.flatMap { ParentProcess.commandLine(of: $0.pid) },
                serverName: LibC.nodeName(),
                attempt: attempt
            )
            let result = AgentClient.exchange(request, socketPath: path)
            switch step(after: result) {
            case .handOver:
                guard case .reply(.password(var password)) = result else { return .internalError }
                defer { WireFormat.wipe(&password) }
                return handOver(&password)
            case .exit(let exit):
                return exit
            case .askTerminal:
                if case .broken(let error) = result {
                    message("no usable answer from the Mac (\(error)), asking here")
                }
                if result == .stale {
                    // Nobody listens, so the file is dead; removing it lets the next login's
                    // forward take its place. Only our own socket gets here (checked above).
                    let removed = unlink(path) == 0
                    for line in staleSocketLines(path: path, removed: removed) { message(line) }
                }
            }
        }

        guard var password = TTYPasswordReader.read(prompt: prompt ?? "Password: ") else { return .noSession }
        defer { WireFormat.wipe(&password) }
        return handOver(&password)
    }

    /// What the helper says when it finds a dead socket, before asking in the terminal.
    public static func staleSocketLines(path: String, removed: Bool) -> [String] {
        [
            "could not reach your Mac: \(path) was left behind by an earlier ssh session.",
            removed
                ? "Removed it. Log out and in again, and sudo asks on your Mac."
                : "Remove it (rm \(path)), then log out and in again.",
            "For good: passgate add <host> on your Mac sets up sshd to replace such files.",
            "Asking here instead.",
        ]
    }

    /// The password and a line break on stdout, nothing else.
    private static func handOver(_ password: inout [UInt8]) -> PassgateExit {
        password.append(0x0A)
        return FileDescriptorIO.writeAll(password, to: STDOUT_FILENO) ? .success : .internalError
    }

    /// One line on stderr. Never the password or anything about it.
    public static func message(_ text: String) {
        _ = FileDescriptorIO.writeAll(Array("passgate-remote: \(text)\n".utf8), to: STDERR_FILENO)
    }
}
