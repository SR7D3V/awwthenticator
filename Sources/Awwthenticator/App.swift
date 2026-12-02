import AuthCore
import SwiftUI

@main
enum Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory) // menu bar only: never in the Dock
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = AppModel()
    private var panel: PanelController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let panel = PanelController(model: model)
        self.panel = panel
        HotKey.shared.action = { panel.toggle() }
        HotKey.shared.update()

        // Start quietly at login. Otherwise open, so it's clear where the app lives.
        let event = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if !atLogin {
            // The menu bar icon needs a moment to get its position.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                panel.show()
                #if DEBUG
                self.applyDemoArguments()
                #endif
            }
        }
    }

    #if DEBUG
    private func applyDemoArguments() {
        let arguments = CommandLine.arguments
        for (flag, screen) in [("add", Screen.add), ("camera", .camera), ("manual", .manual), ("settings", .settings),
                               ("export", .export), ("edit", .edit(model.store.accounts.first?.id ?? UUID()))]
        where arguments.contains("--screen-\(flag)") { model.screen = screen }
        if arguments.contains("--dialog"), let first = model.store.accounts.first { model.askToRemove(first) }
        if arguments.contains("--problem") { model.problem("No QR code found", "Make sure the entire code is visible.") }
        // Sends real key events to the panel: --type vpn [--type-delay ms], then Return. ↓ ↑ ⎋ work too.
        if let i = arguments.firstIndex(of: "--type"), arguments.indices.contains(i + 1), let window = NSApp.keyWindow {
            let delay = arguments.firstIndex(of: "--type-delay").flatMap { Int(arguments[$0 + 1]) } ?? 0
            let special: [Character: UInt16] = ["↓": 125, "↑": 126, "⎋": 53]
            let keys = arguments[i + 1].map { (String($0), special[$0] ?? 200) } + [("\r", 36)]
            for (n, key) in keys.enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delay + n * 30)) {
                    if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                    context: nil, characters: key.0, charactersIgnoringModifiers: key.0, isARepeat: false, keyCode: key.1) {
                        NSApp.postEvent(event, atStart: false)
                    }
                }
            }
        }
        if arguments.contains("--stress") {
            Task {
                for _ in 0..<40 {
                    panel?.show(); try? await Task.sleep(for: .milliseconds(60))
                    panel?.close(); try? await Task.sleep(for: .milliseconds(30))
                }
                try? await Task.sleep(for: .seconds(1))
                FileHandle.standardError.write(Data("live panels after 40 opens: \(DebugCounter.liveViews)\n".utf8))
            }
        }
        if arguments.contains("--happy") { model.say("Copied") }
    }
    #endif

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        panel?.show()
        return false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if url.isFileURL { model.importImage(at: url) } else { model.openLink(url.absoluteString) }
        }
    }
}
