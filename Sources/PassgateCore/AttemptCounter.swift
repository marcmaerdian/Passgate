//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Foundation

/// Counts how often the same sudo has asked, so the panel can say "wrong password".
///
/// sudo starts `passgate askpass` again after a wrong password, as a new process. The only
/// thing both calls share is their parent, so the count is kept in a small marker file per
/// parent. The file holds the count and a timestamp, **never the password**, and only the
/// current user can read it.
public struct AttemptCounter {
    /// After this long without a new call, a marker no longer counts.
    public static let defaultWindow: TimeInterval = 5 * 60

    /// Marker files live here, one per parent process.
    public let directory: URL
    public let window: TimeInterval
    private let now: () -> Date

    private static let filePrefix = "attempt-"

    /// - Parameters:
    ///   - directory: Folder for the markers. Default is a `passgate` folder in the user's
    ///     temporary directory, which macOS already keeps private to the user.
    ///   - window: How long a marker stays valid.
    ///   - now: The clock, passed in so tests can move time forward.
    public init(
        directory: URL = FileManager.default.temporaryDirectory.appending(path: "passgate"),
        window: TimeInterval = AttemptCounter.defaultWindow,
        now: @escaping () -> Date = Date.init
    ) {
        self.directory = directory
        self.window = window
        self.now = now
    }

    /// Records one more call from `parent` and returns its number: 1 for the first call,
    /// 2 and up for repeats within the window.
    ///
    /// Never throws. Counting is a convenience: if the folder cannot be written, the panel
    /// simply shows attempt 1 instead of blocking the password prompt.
    public func nextAttempt(for parent: ProcessIdentity) -> Int {
        let currentTime = now()
        removeExpiredMarkers(at: currentTime)

        let file = markerURL(for: parent)
        let previous = readMarker(at: file, currentTime: currentTime)
        let attempt = previous.map { $0.count + 1 } ?? 1

        writeMarker(count: attempt, time: currentTime, to: file)
        return attempt
    }

    // MARK: - Marker files

    private func markerURL(for parent: ProcessIdentity) -> URL {
        directory.appending(path: "\(Self.filePrefix)\(parent.pid)-\(parent.startTime)")
    }

    /// Format: `<count> <unix time>`, for example `2 1767000000.5`.
    /// Returns `nil` if the file is missing, broken, or older than the window.
    private func readMarker(at file: URL, currentTime: Date) -> (count: Int, time: Date)? {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        let parts = text.split(separator: " ")
        guard parts.count == 2,
              let count = Int(parts[0]), count >= 1,
              let seconds = TimeInterval(parts[1])
        else { return nil }

        let time = Date(timeIntervalSince1970: seconds)
        guard isValid(time, at: currentTime) else { return nil }
        return (count, time)
    }

    private func writeMarker(count: Int, time: Date, to file: URL) {
        let fileManager = FileManager.default
        try? fileManager.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let text = "\(count) \(time.timeIntervalSince1970)"
        fileManager.createFile(
            atPath: file.path(percentEncoded: false),
            contents: Data(text.utf8),
            attributes: [.posixPermissions: 0o600]
        )
    }

    /// Deletes markers whose last call is outside the window. Runs on every call, so the
    /// folder never grows beyond the sudo sessions of the last few minutes.
    private func removeExpiredMarkers(at currentTime: Date) {
        let fileManager = FileManager.default
        guard let names = try? fileManager.contentsOfDirectory(atPath: directory.path(percentEncoded: false)) else {
            return
        }
        for name in names where name.hasPrefix(Self.filePrefix) {
            let file = directory.appending(path: name)
            if readMarker(at: file, currentTime: currentTime) == nil {
                try? fileManager.removeItem(at: file)
            }
        }
    }

    /// A marker counts if it is not older than the window. A time in the future (clock moved
    /// back) does not count either.
    private func isValid(_ time: Date, at currentTime: Date) -> Bool {
        let age = currentTime.timeIntervalSince(time)
        return age >= 0 && age <= window
    }
}
