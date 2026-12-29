//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import CLaunch
import Darwin
import Foundation

/// The listening sockets of the agent: from launchd, or created by hand for testing.
enum AgentSockets {
    /// Name of the socket entry in the LaunchAgent plist (`Sockets` → `Listeners`).
    static let launchdName = "Listeners"

    enum Failure: Error, CustomStringConvertible {
        case notStartedByLaunchd
        case launchd(Int32)
        case unsafeDirectory(String)
        case system(String, Int32)

        var description: String {
            switch self {
            case .notStartedByLaunchd:
                "not started by launchd; load the LaunchAgent, or pass --socket for a foreground run"
            case .launchd(let code):
                "launchd did not hand over the socket (\(String(cString: strerror(code))))"
            case .unsafeDirectory(let path):
                "\(path) must be a directory owned by you with mode 0700"
            case .system(let call, let code):
                "\(call) failed: \(String(cString: strerror(code)))"
            }
        }
    }

    /// Asks launchd for the sockets it holds for us (socket activation). launchd created and
    /// bound them from the plist, and started us because someone connected.
    static func fromLaunchd() throws(Failure) -> [Int32] {
        var descriptors: UnsafeMutablePointer<Int32>? = nil
        var count = 0
        let result = passgate_activate_socket(launchdName, &descriptors, &count)
        guard result == 0 else {
            throw result == ESRCH ? .notStartedByLaunchd : .launchd(result)
        }
        defer { free(descriptors) }
        guard let descriptors, count > 0 else { throw .launchd(ENOENT) }
        return Array(UnsafeBufferPointer(start: descriptors, count: count))
    }

    /// Creates, binds and listens on a socket at `path`, for `passgate agent --socket`.
    ///
    /// The folder must already be private (0700, owned by us), the same rule `passgate setup`
    /// creates it with: anyone who can reach the socket can make the panel appear.
    static func listen(at path: String) throws(Failure) -> Int32 {
        let directory = (path as NSString).deletingLastPathComponent
        guard isPrivateDirectory(directory) else { throw .unsafeDirectory(directory) }

        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(path.utf8)
        guard pathBytes.count < MemoryLayout.size(ofValue: address.sun_path) else {
            throw .system("socket path too long", ENAMETOOLONG)
        }
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            buffer.copyBytes(from: pathBytes)
        }

        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw .system("socket", errno) }

        // A socket left over from an earlier run would make bind fail.
        unlink(path)
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0 else {
            let code = errno
            close(descriptor)
            throw .system("bind", code)
        }
        chmod(path, 0o600)
        guard Darwin.listen(descriptor, 8) == 0 else {
            let code = errno
            close(descriptor)
            throw .system("listen", code)
        }
        return descriptor
    }

    /// true if `path` is a real directory (not a link), owned by us, with no access for others.
    static func isPrivateDirectory(_ path: String) -> Bool {
        var info = stat()
        guard lstat(path, &info) == 0 else { return false }
        let isDirectory = (info.st_mode & S_IFMT) == S_IFDIR
        let othersHaveAccess = (info.st_mode & 0o077) != 0
        return isDirectory && info.st_uid == getuid() && !othersHaveAccess
    }
}
