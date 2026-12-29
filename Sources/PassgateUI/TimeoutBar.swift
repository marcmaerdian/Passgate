//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import AppKit

/// A thin bar that shrinks from full to empty while the time limit runs out.
///
/// Drawn by hand instead of `NSProgressIndicator`, which has rounded ends and its own height.
/// Colours are resolved in `draw(_:)`, so light and dark mode follow the system.
@MainActor
final class TimeoutBar: NSView {
    static let height: CGFloat = 5

    /// 1 is full, 0 is empty.
    var fraction: Double = 1 {
        didSet {
            if fraction != oldValue { needsDisplay = true }
        }
    }

    /// nil: the accent colour. Production hosts get red.
    var color: NSColor? {
        didSet { needsDisplay = true }
    }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setFill()
        bounds.fill()

        (color ?? NSColor.controlAccentColor).withAlphaComponent(0.7).setFill()
        var filled = bounds
        filled.size.width = bounds.width * CGFloat(min(1, max(0, fraction)))
        filled.fill()
    }
}
