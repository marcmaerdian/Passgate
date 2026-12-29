//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import Foundation

/// Runs an action on the main run loop after a delay, while the panel's event loop is running.
///
/// A `Task { @MainActor in … }` would not work here: `PasswordPanel.run()` blocks the main
/// actor inside `NSApplication.run()`, so main-actor tasks only start after the panel is gone.
/// A run-loop timer fires anyway, like the panel's own countdown.
@MainActor
final class DelayedAction: NSObject {
    private let action: @MainActor () -> Void

    init(_ action: @escaping @MainActor () -> Void) {
        self.action = action
    }

    /// The timer keeps this object alive until it fires.
    func schedule(after delay: TimeInterval) {
        let timer = Timer(timeInterval: delay, target: self, selector: #selector(fire), userInfo: nil, repeats: false)
        RunLoop.main.add(timer, forMode: .common)
    }

    @objc private func fire() {
        action()
    }
}
