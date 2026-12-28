import AppKit

/// Reagiert auf Enter, Esc und den Abbrechen-Knopf.
/// Muss eine NSObject-Klasse sein, weil Target/Action über die Objective-C-Laufzeit läuft.
@MainActor
final class PanelController: NSObject, NSTextFieldDelegate {
    /// Enter im Passwortfeld: Passwort an sudo, Länge als Hinweis.
    @objc func submit(_ sender: NSSecureTextField) {
        let password = sender.stringValue
        // sudo liest das Passwort von stdout, bis zum Zeilenumbruch.
        // FileHandle schreibt direkt, ohne Puffer, der bei exit() verloren gehen könnte.
        FileHandle.standardOutput.write(Data((password + "\n").utf8))
        // Hinweise nur auf stderr, damit sie nicht als Passwort bei sudo landen.
        FileHandle.standardError.write(Data("Passgate: Passwort übergeben, Länge \(password.count)\n".utf8))
        exit(0)
    }

    /// Abbrechen-Knopf oder Esc: nichts auf stdout, Exit-Code 1, sudo bricht ab.
    @objc func cancel(_ sender: Any?) {
        FileHandle.standardError.write(Data("Passgate: abgebrochen\n".utf8))
        exit(1)
    }

    /// Esc im aktiven Textfeld landet beim Feld-Editor, nicht beim Fenster.
    /// Hier wird er abgefangen, bevor der Feld-Editor ihn selbst verarbeitet.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            cancel(control)
            return true
        }
        return false
    }
}

@main
@MainActor
struct AutoFillPanel {
    static func main() {
        // App ohne Dock-Symbol und ohne Menüleiste.
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        // Schwebendes Panel mit Titelleiste, zentriert.
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 160),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        panel.title = "Passgate"
        panel.level = .floating
        panel.center()

        // target und delegate sind weak-Referenzen, deshalb hält main() den Controller unten am Leben.
        let controller = PanelController()

        // Inhalt: Hinweis, Passwortfeld, Abbrechen-Knopf.
        let label = NSTextField(labelWithString: "sudo braucht dein Passwort")

        let field = NSSecureTextField()
        field.contentType = .password  // Signal für AutoFill
        field.placeholderString = "Passwort"
        field.widthAnchor.constraint(equalToConstant: 380).isActive = true
        field.target = controller
        field.action = #selector(PanelController.submit(_:))
        field.delegate = controller

        let cancelButton = NSButton(
            title: "Abbrechen",
            target: controller,
            action: #selector(PanelController.cancel(_:))
        )
        cancelButton.keyEquivalent = "\u{1b}"  // Esc, falls das Feld gerade nicht aktiv ist

        let stack = NSStackView(views: [label, field, cancelButton])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        panel.contentView = stack

        // Panel nach vorne, Key-Fenster, Feld fokussieren, App aktivieren.
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
        app.activate()

        withExtendedLifetime(controller) {
            app.run()
        }
    }
}

