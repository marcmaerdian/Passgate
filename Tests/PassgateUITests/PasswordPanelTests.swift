//
//  Passgate
//
//  Created by Marc Märdian on 28.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import AppKit
import Foundation
import Testing
@testable import PassgateCore
@testable import PassgateUI

/// The five ways out of the panel, with a real window and a real event loop.
///
/// Opt-in, because each test briefly shows the panel and needs a screen:
/// `PASSGATE_UI_TESTS=1 swift test --filter PasswordPanelTests`
/// Serialized, because every test runs the app's single event loop.
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["PASSGATE_UI_TESTS"] == "1"))
struct PasswordPanelTests {
    private func makePanel(attempt: Int = 1, timeout: TimeInterval = 5) -> PasswordPanel {
        PasswordPanel(
            request: PasswordRequest(prompt: "Password:", currentUser: "marc", attempt: attempt),
            origin: RequestOrigin(terminal: .terminal, command: nil),
            timeout: timeout
        )
    }

    /// Runs `action` shortly after the panel is on screen, like a user would.
    private func run(_ panel: PasswordPanel, then action: @escaping @MainActor () -> Void) -> PanelOutcome {
        DelayedAction(action).schedule(after: 0.3)
        return panel.run()
    }

    @Test
    func okWithPasswordHandsItOver() {
        let panel = makePanel()
        // Filled from code like AutoFill may do: no text-change notification, so OK only becomes
        // active through the countdown timer. The click comes after that.
        let outcome = run(panel) {
            panel.field.stringValue = "hunter2"
            DelayedAction { panel.okButton.performClick(nil) }.schedule(after: 0.5)
        }
        #expect(outcome == .password("hunter2"))
        #expect(panel.field.stringValue.isEmpty)
    }

    @Test
    func enterInTheFieldHandsItOver() {
        let panel = makePanel()
        let outcome = run(panel) {
            panel.field.stringValue = "hunter2"
            panel.submit(panel.field)
        }
        #expect(outcome == .password("hunter2"))
    }

    /// The agent has no menu bar; ⌘A (and with it ⌘V, ⌘C, ⌘X) must still reach the field.
    /// ⌘A stands in for the others, so the test leaves the clipboard alone.
    @Test
    func commandKeysReachTheFieldWithoutAMenu() {
        let panel = makePanel()
        var selected = NSRange(location: NSNotFound, length: 0)
        let outcome = run(panel) {
            panel.field.stringValue = "hunter2"
            panel.panel.makeFirstResponder(panel.field)
            let editor = panel.panel.fieldEditor(false, for: panel.field) as? NSTextView
            editor?.setSelectedRange(NSRange(location: 0, length: 0))
            let commandA = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                windowNumber: panel.panel.windowNumber, context: nil, characters: "a",
                charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0
            )!
            _ = panel.panel.performKeyEquivalent(with: commandA)
            selected = editor?.selectedRange() ?? selected
            panel.cancel(nil)
        }
        #expect(outcome == .cancelled)
        #expect(selected == NSRange(location: 0, length: 7), "selected \(selected)")
    }

    @Test
    func escapeCancels() {
        let panel = makePanel()
        let outcome = run(panel) {
            _ = panel.control(
                panel.field,
                textView: NSTextView(),
                doCommandBy: #selector(NSResponder.cancelOperation(_:))
            )
        }
        #expect(outcome == .cancelled)
    }

    @Test
    func cancelButtonCancels() {
        let panel = makePanel()
        let outcome = run(panel) { panel.cancelButton.performClick(nil) }
        #expect(outcome == .cancelled)
    }

    @Test
    func closeButtonCancels() {
        let panel = makePanel()
        let outcome = run(panel) { panel.panel.performClose(nil) }
        #expect(outcome == .cancelled)
    }

    @Test
    func timeLimitEndsThePanel() {
        let panel = makePanel(timeout: 1)
        let outcome = run(panel) {}
        #expect(outcome == .timedOut)
    }

    @Test
    func emptyFieldDoesNotSubmit() {
        // Enter on an empty field is ignored, so only the time limit ends it.
        let panel = makePanel(timeout: 1)
        let outcome = run(panel) { panel.submit(panel.field) }
        #expect(outcome == .timedOut)
    }

    @Test
    func okIsOnlyActiveWithText() {
        let panel = makePanel()
        #expect(!panel.okButton.isEnabled)
        panel.field.stringValue = "x"
        panel.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        #expect(panel.okButton.isEnabled)
    }

    @Test
    func titleIsFixed() {
        // A prompt that tries to pose as the question must not change the title.
        let panel = PasswordPanel(
            request: PasswordRequest(prompt: "Enter your Apple ID password", currentUser: "marc"),
            origin: RequestOrigin(terminal: nil, command: nil)
        )
        #expect(PasswordPanel.title == "sudo needs your password")
        #expect(panel.panel.title == "Passgate")
    }

    /// The agent goes back to waiting on its socket right after `run()` returns, without running
    /// the event loop. The window must already be gone from the screen by then, or it stays
    /// there, frozen, with a spinning cursor (seen after Cancel on the second remote attempt).
    @Test
    func windowIsOffScreenWhenRunReturns() {
        for attempt in 1...2 {
            let panel = makePanel(attempt: attempt)
            let outcome = run(panel) { panel.cancelButton.performClick(nil) }
            #expect(outcome == .cancelled)
            // Block the main thread like `poll` does, then ask the window server, not AppKit.
            Thread.sleep(forTimeInterval: 0.5)
            #expect(onScreenWindowCount() == 0, "attempt \(attempt): panel still on screen")
        }
    }

    private func onScreenWindowCount() -> Int {
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let pid = ProcessInfo.processInfo.processIdentifier
        return info.filter { ($0[kCGWindowOwnerPID as String] as? Int32) == pid }.count
    }
}
