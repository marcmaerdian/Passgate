//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import PassgateWire

/// Counts how often the same sudo on the server has asked, like `AttemptCounter` on the Mac.
///
/// sudo starts the helper again after a wrong password. A tiny marker file per sudo process
/// holds `<count> <unix time>`, **never the password**. It lives in `$XDG_RUNTIME_DIR/passgate`
/// (a private tmpfs on systemd hosts) or `~/.cache/passgate`, created with mode 0700.
public struct AttemptStore {
    public static let window = 5 * 60
    static let prefix = "attempt-"

    public let directory: String
    private let now: () -> Int

    public init(directory: String, now: @escaping () -> Int = { Int(time(nil)) }) {
        self.directory = directory
        self.now = now
    }

    /// The default folder, `nil` without `$XDG_RUNTIME_DIR` and `$HOME`.
    public static func defaultDirectory() -> String? {
        if let runtime = LibC.environment("XDG_RUNTIME_DIR") {
            return runtime + "/passgate"
        }
        return LibC.environment("HOME").map { $0 + "/.cache/passgate" }
    }

    /// Records one more call from `parent` and returns its number. Never fails: without a usable
    /// folder every call counts as attempt 1, which only loses the "wrong password" hint.
    public func nextAttempt(for parent: ParentProcess) -> Int {
        guard prepareDirectory() else { return 1 }
        let currentTime = now()
        removeExpired(at: currentTime)

        let path = "\(directory)/\(Self.prefix)\(parent.pid)-\(parent.startTime)"
        let previous = LibC.readFile(path, limit: 64).flatMap { Self.parseMarker(String(decoding: $0, as: UTF8.self)) }
        let attempt = Self.next(after: previous, at: currentTime)
        write("\(attempt) \(currentTime)", to: path)
        return attempt
    }

    // MARK: - Rules, pure

    /// `<count> <unix time>` → values, `nil` for anything else.
    static func parseMarker(_ text: String) -> (count: Int, time: Int)? {
        let parts = text.split(separator: " ")
        guard parts.count == 2, let count = Int(parts[0]), count >= 1, let time = Int(parts[1]) else { return nil }
        return (count, time)
    }

    /// 1 without a valid earlier marker, otherwise one more. A marker counts for `window`
    /// seconds; one from the future (clock moved back) does not count.
    static func next(after previous: (count: Int, time: Int)?, at currentTime: Int) -> Int {
        guard let previous, isValid(previous.time, at: currentTime) else { return 1 }
        return previous.count + 1
    }

    static func isValid(_ time: Int, at currentTime: Int) -> Bool {
        let age = currentTime - time
        return age >= 0 && age <= window
    }

    // MARK: - Files

    /// Creates the folder with 0700 and checks it is a real directory owned by us.
    private func prepareDirectory() -> Bool {
        if mkdir(directory, 0o700) != 0 && errno != EEXIST {
            // ~/.cache may not exist yet.
            let parent = String(directory[..<(directory.lastIndex(of: "/") ?? directory.endIndex)])
            guard !parent.isEmpty, mkdir(parent, 0o700) == 0 || errno == EEXIST,
                  mkdir(directory, 0o700) == 0 || errno == EEXIST
            else { return false }
        }
        var info = stat()
        guard lstat(directory, &info) == 0 else { return false }
        return (info.st_mode & S_IFMT) == S_IFDIR && info.st_uid == getuid() && (info.st_mode & 0o077) == 0
    }

    private func write(_ text: String, to path: String) {
        let descriptor = open(path, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else { return }
        _ = FileDescriptorIO.writeAll(Array(text.utf8), to: descriptor)
        close(descriptor)
    }

    private func removeExpired(at currentTime: Int) {
        guard let folder = opendir(directory) else { return }
        defer { closedir(folder) }
        while let entry = readdir(folder) {
            let name = withUnsafeBytes(of: entry.pointee.d_name) { buffer in
                String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
            }
            guard name.hasPrefix(Self.prefix) else { continue }
            let path = "\(directory)/\(name)"
            let marker = LibC.readFile(path, limit: 64).flatMap { Self.parseMarker(String(decoding: $0, as: UTF8.self)) }
            if marker.map({ !Self.isValid($0.time, at: currentTime) }) ?? true {
                unlink(path)
            }
        }
    }
}
