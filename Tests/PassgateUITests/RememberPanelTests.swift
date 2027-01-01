//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

import AppKit
import Foundation
import Testing
@testable import PassgateCore
@testable import PassgateUI

/// The panel with a saved password (Touch ID) and with the "remember" checkbox.
///
/// Same opt-in as `PasswordPanelTests`. With `PASSGATE_RENDER_DIR` set, each state is also
/// written there as a PNG, to compare with the design.
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["PASSGATE_UI_TESTS"] == "1"))
struct RememberPanelTests {
    private func display(production: Bool) -> RemoteDisplay {
        RemoteDisplay(
            hostTitle: production ? "web-prd" : "web",
            hostDetail: production ? "jane@web-prd.example.com" : "jane@web.example.com",
            isVerified: true, isProduction: production, serverClaim: nil
        )
    }

    private func saved(
        answer: SavedPasswordAsk.Answer?,
        cancelled: @escaping @MainActor () -> Void = {}
    ) -> SavedPasswordAsk {
        SavedPasswordAsk(
            reason: "send the saved password to web",
            unlock: { _, reply in
                // nil: like a dialog nobody answers.
                guard let answer else { return }
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) { reply(answer) }
            },
            cancel: cancelled,
            rememberInstead: RememberChoice(label: "Remember the new password · Touch ID", startsChecked: true)
        )
    }

    private func panel(
        production: Bool = false, attempt: Int = 1, notice: PanelNotice? = nil,
        remember: RememberChoice? = nil, saved: SavedPasswordAsk? = nil
    ) -> PasswordPanel {
        PasswordPanel(
            request: PasswordRequest(prompt: "[sudo] password for marc:", currentUser: "marc", attempt: attempt),
            origin: RequestOrigin(terminal: nil, command: "systemctl restart nginx"),
            remote: display(production: production),
            timeout: 5,
            notice: notice,
            remember: remember,
            saved: saved
        )
    }

    private func run(_ panel: PasswordPanel, then action: @escaping @MainActor () -> Void) -> PanelOutcome {
        DelayedAction(action).schedule(after: 0.3)
        return panel.run()
    }

    @Test
    func touchIDApprovedSendsTheSavedPassword() {
        var dialogClosed = false
        let outcome = panel(saved: saved(answer: .approved, cancelled: { dialogClosed = true })).run()
        #expect(outcome == .savedPasswordApproved)
        // Closing it would invalidate the approval, and the saved password would not open.
        #expect(!dialogClosed)
    }

    @Test
    func touchIDFailedSwitchesToTheField() {
        let panel = panel(saved: saved(answer: .notApproved))
        let outcome = run(panel) {
            DelayedAction {
                panel.field.stringValue = "hunter2"
                panel.submit(panel.field)
            }.schedule(after: 0.3)
        }
        #expect(outcome == .password("hunter2"))
        #expect(panel.rememberChecked)
    }

    @Test
    func typeADifferentPasswordClosesTheSystemDialog() {
        var dialogClosed = false
        let panel = panel(saved: saved(answer: nil, cancelled: { dialogClosed = true }))
        let outcome = run(panel) {
            panel.typeInsteadButton.performClick(nil)
            panel.rememberBox.state = .off
            panel.field.stringValue = "new-one"
            panel.submit(panel.field)
        }
        #expect(dialogClosed)
        #expect(outcome == .password("new-one"))
        #expect(!panel.rememberChecked)
    }

    @Test
    func checkboxIsReadWithThePassword() {
        let panel = panel(remember: RememberChoice(label: "Remember for web on this Mac · Touch ID", startsChecked: true))
        let outcome = run(panel) {
            panel.field.stringValue = "hunter2"
            panel.submit(panel.field)
        }
        #expect(outcome == .password("hunter2"))
        #expect(panel.rememberChecked)
    }

    @Test
    func productionCheckboxStartsUnticked() {
        let panel = panel(production: true, remember: RememberChoice(label: "Remember for web-prd on this Mac · Touch ID", startsChecked: false))
        let outcome = run(panel) {
            panel.field.stringValue = "hunter2"
            panel.submit(panel.field)
        }
        #expect(outcome == .password("hunter2"))
        #expect(!panel.rememberChecked)
    }

    @Test
    func cancelInTouchIDModeClosesTheDialogToo() {
        var dialogClosed = false
        let panel = panel(saved: saved(answer: nil, cancelled: { dialogClosed = true }))
        let outcome = run(panel) { panel.cancel(nil) }
        #expect(outcome == .cancelled)
        #expect(dialogClosed)
    }

    /// The four states of the design, as images.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["PASSGATE_RENDER_DIR"] != nil))
    func renderTheFourStates() throws {
        let folder = URL(filePath: ProcessInfo.processInfo.environment["PASSGATE_RENDER_DIR"]!)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let states: [(String, PasswordPanel)] = [
            ("1-first-time", panel(remember: RememberChoice(label: "Remember for web on this Mac · Touch ID", startsChecked: true))),
            ("2-remembered", panel(saved: saved(answer: nil))),
            ("3-production-remembered", panel(production: true, saved: saved(answer: nil))),
            ("3b-production-first-time", panel(production: true, remember: RememberChoice(label: "Remember for web-prd on this Mac · Touch ID", startsChecked: false))),
            ("4-saved-rejected", panel(attempt: 2, notice: .savedRejected, remember: RememberChoice(label: "Remember the new password · Touch ID", startsChecked: true))),
        ]
        for appearance in [NSAppearance.Name.darkAqua, .aqua] {
            for (name, panel) in states {
                panel.panel.appearance = NSAppearance(named: appearance)
                let image = snapshot(panel.panel)
                let suffix = appearance == .darkAqua ? "dark" : "light"
                try image.write(to: folder.appending(path: "\(name)-\(suffix).png"))
            }
        }
    }

    /// The whole window, title bar included, drawn from its frame view.
    private func snapshot(_ window: NSWindow) -> Data {
        window.center()
        window.orderFrontRegardless()
        window.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        defer { window.orderOut(nil) }
        guard let frameView = window.contentView?.superview,
              let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds)
        else { return Data() }
        frameView.cacheDisplay(in: frameView.bounds, to: rep)
        return rep.representation(using: .png, properties: [:]) ?? Data()
    }
}
