//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import AppKit

/// Wraps one view and draws a rounded, subtle background behind it, with padding.
///
/// Used instead of `NSBox`, which does not take its height from its content under Auto Layout.
/// The colour is resolved in `draw(_:)`, so light and dark mode follow the system.
@MainActor
final class RoundedBackgroundView: NSView {
    private let fillColor: NSColor
    private let cornerRadius: CGFloat

    init(wrapping content: NSView, padding: NSEdgeInsets, fillColor: NSColor = .quaternarySystemFill, cornerRadius: CGFloat = 6) {
        self.fillColor = fillColor
        self.cornerRadius = cornerRadius
        super.init(frame: .zero)

        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: topAnchor, constant: padding.top),
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding.left),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding.right),
            content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -padding.bottom),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("not used from Interface Builder")
    }

    override func draw(_ dirtyRect: NSRect) {
        fillColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: cornerRadius, yRadius: cornerRadius).fill()
    }
}
