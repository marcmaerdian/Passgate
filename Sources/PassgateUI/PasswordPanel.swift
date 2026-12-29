//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import AppKit
import QuartzCore
import PassgateCore

/// The floating password panel:
/// timeout bar, header with logo and fixed title, the command, a status row, and the input row
/// with the password field and the buttons at the very bottom.
///
/// Usage: `PasswordPanel(request:origin:).run()` shows the panel, blocks until it is closed and
/// returns how. Only call it when `PromptChannel` chose `.panel`: without a window server,
/// AppKit aborts the process.
@MainActor
public final class PasswordPanel: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    public static let defaultTimeout: TimeInterval = 60

    /// The title is fixed on purpose. The prompt comes from outside (`sudo -p`) and must never
    /// be able to pose as the question.
    static let title = "sudo needs your password"
    /// Title for requests from a server. The host itself is shown big right below it, taken
    /// from the Mac's ssh connection, never from the server.
    static let remoteTitle = "sudo on a server needs your password"

    static let width: CGFloat = 440
    static let inset: CGFloat = 20
    /// Fixed, so the window does not jump when the warning appears from attempt 2 on.
    static let statusRowHeight: CGFloat = 18

    private let request: PasswordRequest
    private let origin: RequestOrigin
    private let remote: RemoteDisplay?
    private let timeout: TimeInterval

    // Internal instead of private, so the tests can drive the panel.
    let panel: NSPanel
    let field = NSSecureTextField()
    let okButton = NSButton(title: "OK", target: nil, action: nil)
    let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)
    let timeoutBar = TimeoutBar()

    private var deadline = Date.distantFuture
    private var timer: Timer?
    private var outcome: PanelOutcome?

    /// - Parameters:
    ///   - remote: Set for requests from a server (`passgate agent`). Then the host is shown big,
    ///     and user and command are marked as coming from the server.
    public init(
        request: PasswordRequest,
        origin: RequestOrigin,
        remote: RemoteDisplay? = nil,
        timeout: TimeInterval = PasswordPanel.defaultTimeout
    ) {
        self.request = request
        self.origin = origin
        self.remote = remote
        self.timeout = timeout
        self.panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 200),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        super.init()
        buildContent()
    }

    // MARK: - Running

    /// Shows the panel and returns once it is closed. Runs the app's event loop meanwhile.
    public func run() -> PanelOutcome {
        let app = NSApplication.shared
        // No Dock icon, no menu bar, but allowed to come to the front. Proven in the spike.
        app.setActivationPolicy(.accessory)

        deadline = Date().addingTimeInterval(timeout)
        startTimer()

        panel.center()
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
        app.activate()
        // Started by launchd (`passgate agent`), no terminal handed us the focus. macOS may then
        // refuse to activate us; ordering the floating panel to the front at least shows it.
        if remote != nil {
            panel.orderFrontRegardless()
        }

        app.run()
        removeFromScreen()
        return outcome ?? .cancelled
    }

    /// `orderOut` only marks the window as hidden; the window server learns of it the next time
    /// the event loop runs. The agent goes straight back to waiting on its socket instead, so
    /// without this the panel stayed on screen, frozen, with a spinning cursor.
    private func removeFromScreen() {
        panel.orderOut(nil)
        panel.close()
        CATransaction.flush()
        let app = NSApplication.shared
        while let event = app.nextEvent(matching: .any, until: Date(), inMode: .default, dequeue: true) {
            app.sendEvent(event)
        }
    }

    /// Ends the panel exactly once, whichever way comes first.
    private func finish(_ result: PanelOutcome) {
        guard outcome == nil else { return }
        outcome = result

        timer?.invalidate()
        timer = nil
        // The password now lives only in `outcome`. Swift strings cannot be wiped, so the
        // best we can do is not keep further copies around: end editing first, so the field
        // editor lets go of its text, then empty the field.
        panel.makeFirstResponder(nil)
        field.stringValue = ""
        panel.orderOut(nil)

        let app = NSApplication.shared
        app.stop(nil)
        // `stop` only takes effect after the next event. Post one, so `run()` returns at once.
        if let wakeUp = NSEvent.otherEvent(
            with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0
        ) {
            app.postEvent(wakeUp, atStart: true)
        }
    }

    // MARK: - Actions

    /// OK button or Enter in the field. An empty field is ignored.
    @objc func submit(_ sender: Any?) {
        let password = field.stringValue
        guard !password.isEmpty else { return }
        finish(.password(password))
    }

    /// Cancel button or Escape.
    @objc func cancel(_ sender: Any?) {
        finish(.cancelled)
    }

    /// The close button in the title bar.
    public func windowShouldClose(_ sender: NSWindow) -> Bool {
        finish(.cancelled)
        return false  // `finish` already hid the panel.
    }

    public func controlTextDidChange(_ notification: Notification) {
        refreshOKButton()
    }

    /// Escape inside the field goes to the field editor, not to the Cancel button. Caught here.
    /// (While the AutoFill menu is open, the first Escape closes that menu instead.)
    public func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard commandSelector == #selector(NSResponder.cancelOperation(_:)) else { return false }
        cancel(control)
        return true
    }

    // MARK: - Timeout

    private func startTimer() {
        // Target/selector instead of a closure: no Sendable juggling with self.
        // Mode `.common`, so it keeps firing while a menu (like AutoFill's) tracks the mouse.
        // 0.1 s keeps the shrinking bar smooth.
        let timer = Timer(timeInterval: 0.1, target: self, selector: #selector(tick(_:)), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    @objc private func tick(_ timer: Timer) {
        // AutoFill may fill the field without a text-change notification; checking here
        // makes sure OK becomes active within a tenth of a second anyway.
        refreshOKButton()

        let remaining = deadline.timeIntervalSinceNow
        timeoutBar.fraction = max(0, remaining / timeout)
        if remaining <= 0 {
            finish(.timedOut)
        }
    }

    private func refreshOKButton() {
        okButton.isEnabled = !field.stringValue.isEmpty
    }

    // MARK: - Layout

    private func buildContent() {
        panel.title = "Passgate"
        panel.level = .floating
        // NSPanel hides itself when the app loses focus. Clicking the terminal must not make
        // the question disappear while sudo is still waiting.
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.delegate = self

        // The input row is always last: macOS opens the AutoFill menu below the password field,
        // so anything under it would be covered. This way the menu hangs below the window.
        var rows: [NSView] = [makeHeader()]
        if let remote {
            rows.append(makeHostRow(remote))
        }
        if let command = origin.command {
            rows.append(makeCommandBox(command))
        }
        rows.append(contentsOf: [makeStatusRow(), makeInputRow()])

        let stack = NSStackView(views: rows)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 16, left: Self.inset, bottom: Self.inset, right: Self.inset)
        stack.translatesAutoresizingMaskIntoConstraints = false
        for row in rows {
            row.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -2 * Self.inset).isActive = true
        }

        // The bar sits outside the stack: flush under the title bar, edge to edge.
        let content = NSView()
        timeoutBar.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(timeoutBar)
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            content.widthAnchor.constraint(equalToConstant: Self.width),
            timeoutBar.topAnchor.constraint(equalTo: content.topAnchor),
            timeoutBar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            timeoutBar.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            timeoutBar.heightAnchor.constraint(equalToConstant: TimeoutBar.height),
            stack.topAnchor.constraint(equalTo: timeoutBar.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])

        panel.contentView = content
        panel.setContentSize(content.fittingSize)
        configureField()
    }

    /// Logo, fixed title, and "for jane · Terminal" below it.
    private func makeHeader() -> NSView {
        let logo = NSImageView(image: LogoImage.image ?? NSImage())
        logo.imageScaling = .scaleProportionallyUpOrDown
        logo.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            logo.widthAnchor.constraint(equalToConstant: 40),
            logo.heightAnchor.constraint(equalToConstant: 40),
        ])

        let title = NSTextField(labelWithString: remote == nil ? Self.title : Self.remoteTitle)
        title.font = .systemFont(ofSize: 15, weight: .semibold)

        let meta = NSTextField(labelWithAttributedString: metaText())
        meta.lineBreakMode = .byTruncatingTail
        meta.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let texts = NSStackView(views: [title, meta])
        texts.orientation = .vertical
        texts.alignment = .leading
        texts.spacing = 2

        let header = NSStackView(views: [logo, texts])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 12
        return header
    }

    /// "for **jane** · Terminal"
    private func metaText() -> NSAttributedString {
        let size: CGFloat = 12
        let plain: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]
        var bold = plain
        bold[.font] = NSFont.systemFont(ofSize: size, weight: .semibold)

        let text = NSMutableAttributedString(string: "for ", attributes: plain)
        text.append(NSAttributedString(string: request.user, attributes: bold))
        if remote != nil {
            text.append(NSAttributedString(string: " · from server", attributes: plain))
        } else if let terminal = origin.terminal {
            text.append(NSAttributedString(string: " · \(terminal.displayName)", attributes: plain))
        }
        return text
    }

    /// The host, big, as the Mac's ssh resolved it. A red PRD badge for production hosts, and an
    /// orange line when the Mac could not verify which host is asking.
    private func makeHostRow(_ remote: RemoteDisplay) -> NSView {
        let name = NSTextField(labelWithString: remote.hostTitle)
        name.font = .systemFont(ofSize: 22, weight: .bold)
        name.lineBreakMode = .byTruncatingTail
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        var nameViews: [NSView] = [name]
        if remote.isProduction {
            nameViews.append(makeBadge("PRD", color: .systemRed))
        }
        let nameLine = NSStackView(views: nameViews)
        nameLine.orientation = .horizontal
        nameLine.alignment = .centerY
        nameLine.spacing = 8

        let detail = NSTextField(labelWithString: remote.hostDetail)
        detail.font = .systemFont(ofSize: 12)
        detail.textColor = remote.isVerified ? .secondaryLabelColor : .systemOrange
        detail.lineBreakMode = .byTruncatingTail
        detail.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        var lines: [NSView] = [nameLine, detail]
        if let claim = remote.serverClaim {
            let claimLabel = NSTextField(labelWithString: "server calls itself \(claim)")
            claimLabel.font = .systemFont(ofSize: 11)
            claimLabel.textColor = .tertiaryLabelColor
            claimLabel.lineBreakMode = .byTruncatingTail
            claimLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            lines.append(claimLabel)
        }

        let stack = NSStackView(views: lines)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        return stack
    }

    /// Small coloured capsule with white text, for example the PRD badge.
    private func makeBadge(_ text: String, color: NSColor) -> NSView {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 11, weight: .bold)
        label.textColor = .white
        return RoundedBackgroundView(
            wrapping: label,
            padding: NSEdgeInsets(top: 2, left: 6, bottom: 2, right: 6),
            fillColor: color,
            cornerRadius: 4
        )
    }

    /// Rounded box: small "command" label, then sudo's command line in monospace.
    /// The text is already cleaned and is only displayed, never interpreted.
    private func makeCommandBox(_ command: String) -> NSView {
        let label = NSTextField(labelWithString: remote == nil ? "command" : "command from server")
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        label.setContentHuggingPriority(.required, for: .horizontal)

        let code = NSTextField(labelWithString: command)
        code.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        code.lineBreakMode = .byTruncatingTail
        code.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        code.toolTip = command

        let line = NSStackView(views: [label, code])
        line.orientation = .horizontal
        line.alignment = .firstBaseline
        line.spacing = 8

        return RoundedBackgroundView(wrapping: line, padding: NSEdgeInsets(top: 8, left: 10, bottom: 8, right: 10))
    }

    /// Red warning from attempt 2 on. On attempt 1 the row stays empty but keeps its height.
    private func makeStatusRow() -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        row.heightAnchor.constraint(equalToConstant: Self.statusRowHeight).isActive = true
        guard request.attempt > 1 else { return row }

        let symbol = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: "Warning")
        let icon = NSImageView(image: symbol ?? NSImage())
        icon.contentTintColor = .systemRed

        let label = NSTextField(labelWithString: "Wrong password, try again")
        label.textColor = .systemRed
        label.font = .systemFont(ofSize: 12)

        let warning = NSStackView(views: [icon, label])
        warning.orientation = .horizontal
        warning.spacing = 5
        warning.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(warning)
        NSLayoutConstraint.activate([
            warning.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            warning.centerYAnchor.constraint(equalTo: row.centerYAnchor),
        ])
        return row
    }

    /// Password field filling the width, then Cancel and OK.
    private func makeInputRow() -> NSView {
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)

        cancelButton.target = self
        cancelButton.action = #selector(cancel(_:))
        cancelButton.keyEquivalent = "\u{1b}"  // Escape, when the field is not focused

        okButton.target = self
        okButton.action = #selector(submit(_:))
        okButton.keyEquivalent = "\r"  // default button: Enter, drawn in the accent colour
        okButton.isEnabled = false

        for button in [cancelButton, okButton] {
            button.setContentHuggingPriority(.required, for: .horizontal)
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: 76).isActive = true
        }

        let row = NSStackView(views: [field, cancelButton, okButton])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        return row
    }

    private func configureField() {
        field.contentType = .password  // tells macOS to offer AutoFill from the Passwords app
        field.placeholderString = "Password"
        // The raw prompt from sudo is no longer shown in the panel, only on hover.
        if let prompt = request.promptText {
            field.toolTip = "sudo prompt: \(prompt)"
        }
        field.target = self
        field.action = #selector(submit(_:))
        field.delegate = self
    }
}
