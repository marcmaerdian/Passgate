//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. All rights reserved.
//

import Darwin

/// Identifies one running process, even after its PID has been reused.
///
/// A PID alone is not enough: once sudo exits, macOS may hand the same number to an unrelated
/// process later. PID plus start time is unique for the lifetime of the machine.
public struct ProcessIdentity: Hashable, Sendable {
    public let pid: pid_t
    /// Start time in microseconds since 1970, as the kernel reports it.
    public let startTime: UInt64

    public init(pid: pid_t, startTime: UInt64) {
        self.pid = pid
        self.startTime = startTime
    }

    /// The process that started us. When sudo runs `passgate askpass`, that is sudo.
    public static func parent() -> ProcessIdentity? {
        of(pid: getppid())
    }

    /// Looks the process up with `sysctl` (`KERN_PROC_PID`). Works for processes of other
    /// users too, including sudo running as root. `nil` if there is no such process.
    public static func of(pid: pid_t) -> ProcessIdentity? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]

        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0 else { return nil }
        // For an unknown PID sysctl still succeeds, but returns no data.
        guard size > 0, info.kp_proc.p_pid == pid else { return nil }

        // In C this is the macro `p_starttime`; Swift only sees the union member behind it.
        let start = info.kp_proc.p_un.__p_starttime
        let micros = UInt64(start.tv_sec) * 1_000_000 + UInt64(start.tv_usec)
        return ProcessIdentity(pid: pid, startTime: micros)
    }
}
