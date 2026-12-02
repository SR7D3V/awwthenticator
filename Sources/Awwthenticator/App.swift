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
            }
        }
    }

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
