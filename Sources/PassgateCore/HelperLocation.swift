//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Foundation

/// Where `passgate remote install` finds the Linux helpers.
///
/// Order: `--helper-dir`, then `$PASSGATE_HELPER_DIR`, then `../share/passgate` next to the
/// real `passgate` binary (where Homebrew puts them), then `dist/` in the current folder
/// (written by `Scripts/build-remote.sh` in a checkout).
public enum HelperLocation {
    /// - Parameters:
    ///   - executable: The real path of the running `passgate`, links resolved.
    ///   - exists: Whether a folder exists, passed in so the order is testable.
    public static func folder(
        explicit: String?,
        environment: String?,
        executable: URL?,
        currentDirectory: URL,
        exists: (URL) -> Bool
    ) -> URL {
        if let explicit { return URL(filePath: explicit) }
        if let environment, !environment.isEmpty { return URL(filePath: environment) }
        if let besideBinary = shareFolder(besideExecutable: executable), exists(besideBinary) {
            return besideBinary
        }
        return currentDirectory.appending(path: "dist")
    }

    /// `<prefix>/bin/passgate` → `<prefix>/share/passgate`.
    static func shareFolder(besideExecutable executable: URL?) -> URL? {
        executable?.deletingLastPathComponent()
            .appending(path: "../share/passgate").standardizedFileURL
    }

    /// The absolute path of the running binary with links resolved.
    ///
    /// Not `CommandLine.arguments[0]`: started through `PATH` that is just `passgate`, and a
    /// Homebrew install is a link from `<prefix>/bin` into the Cellar.
    public static func runningExecutable() -> URL? {
        Bundle.main.executableURL?.resolvingSymlinksInPath()
    }
}
