//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Darwin
import Foundation

/// Finds out which host a request on the agent socket comes from, on the Mac alone.
///
/// The way: the process at the other end of the accepted connection is the user's ssh client
/// that carries the `RemoteForward` (`LOCAL_PEERPID`). Its arguments (`KERN_PROCARGS2`, allowed
/// for own processes) name the destination, and `ssh -G` resolves it through `~/.ssh/config`
/// without connecting. Nothing the server sends goes into this.
public enum SSHPeer {
    /// The process id at the other end of a connected Unix socket.
    public static func peerPID(of socket: Int32) -> pid_t? {
        var pid: pid_t = 0
        var size = socklen_t(MemoryLayout<pid_t>.size)
        guard getsockopt(socket, SOL_LOCAL, LOCAL_PEERPID, &pid, &size) == 0, pid > 0 else { return nil }
        return pid
    }

    /// The user id at the other end of a connected Unix socket.
    public static func peerUID(of socket: Int32) -> uid_t? {
        var uid: uid_t = 0
        var gid: gid_t = 0
        guard getpeereid(socket, &uid, &gid) == 0 else { return nil }
        return uid
    }

    /// Who sent the request, from the peer process id.
    public static func origin(ofPeer pid: pid_t) -> RemoteOrigin {
        let executable = ProcessTable.executablePath(of: pid)
        guard let executable, isSSH(executablePath: executable) else {
            return .notSSH(executable: executable)
        }
        guard let arguments = ProcessTable.arguments(of: pid),
              let invocation = SSHInvocation.parse(arguments: arguments)
        else {
            return .sshUnresolved(destination: nil)
        }
        guard let host = resolve(invocation, with: executable) else {
            return .sshUnresolved(destination: invocation.destination)
        }
        return .ssh(host)
    }

    /// `ssh`, wherever it is installed (`/usr/bin/ssh`, Homebrew, MacPorts).
    static func isSSH(executablePath: String) -> Bool {
        executablePath.split(separator: "/").last == "ssh"
    }

    /// Runs the same ssh binary with `-G`, so the result matches the session exactly.
    static func resolve(_ invocation: SSHInvocation, with executable: String) -> SSHHost? {
        let process = Process()
        process.executableURL = URL(filePath: executable)
        process.arguments = invocation.configDumpArguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return nil
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return SSHHost.parseConfigDump(String(decoding: data, as: UTF8.self), destination: invocation.destination)
    }
}
