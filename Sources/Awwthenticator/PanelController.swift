import Carbon.HIToolbox
import SwiftUI

private final class RetroPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// The menu bar icon and the one panel that holds the whole app.
@MainActor
final class PanelController: NSObject {
    static let width: CGFloat = 440
    private var height: CGFloat = 480
    /// Set when the panel opens, so it grows and shrinks from the top.
    private var top: CGFloat = 0

    private let model: AppModel
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let panel: RetroPanel
    private var previousApp: NSRunningApplication?
    private var monitors: [Any] = []

    /// macOS can report a click on the icon twice: to the icon, and as a click outside
    /// the panel, in either order. Reports this close together are the same click.
    private static let sameClick: TimeInterval = 0.4
    private var openedAt = Date.distantPast
    private var closedByClick = Date.distantPast

    init(model: AppModel) {
        self.model = model
        // Non-activating: typing works here while the app you came from stays in front.
        panel = RetroPanel(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: height),
                           styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        super.init()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.animationBehavior = .none
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.appearance = NSAppearance(named: .aqua)
        panel.title = "Awwthenticator"

        item.button?.image = Self.menuBarIcon
        item.button?.toolTip = "Awwthenticator"
        item.button?.setAccessibilityLabel("Awwthenticator")
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])

        model.showPanel = { [weak self] in self?.show() }
        model.closePanel = { [weak self] in self?.close() }
        model.resizePanel = { [weak self] in self?.resize(to: $0) }
        model.lock.onAuthenticated = { [weak self] in self?.panel.makeKey() }
    }

    private static var menuBarIcon: NSImage {
        let rows = PixelArt.glyph
        let image = NSImage(size: NSSize(width: 16, height: rows.count), flipped: false) { rect in
            PixelArt.draw(rows, in: NSGraphicsContext.current!.cgContext, at: .zero, pixel: 1, height: rect.height)
            return true
        }
        image.isTemplate = true
        return image
    }

    @objc private func clicked() {
        guard NSApp.currentEvent?.type == .rightMouseDown else {
            // This click may have just closed the panel as an outside click. Don't reopen it.
            if Date.now.timeIntervalSince(closedByClick) > Self.sameClick { toggle() }
            return
        }
        let menu = NSMenu()
        menu.addItem(withTitle: "Settings…", action: #selector(openSettingsScreen), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Awwthenticator", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }

    @objc private func openSettingsScreen() { model.screen = .settings; show() }

    func toggle() { if panel.isVisible { close() } else { show() } }

    func show() {
        if panel.isVisible { panel.makeKeyAndOrderFront(nil); return }
        let front = NSWorkspace.shared.frontmostApplication
        previousApp = front == .current ? nil : front
        if model.store.loadError != nil { model.store.reload() } // the Keychain may be available now
        if model.selection == nil { model.selection = model.store.accounts.first?.id }
        let root = RootView().environmentObject(model).environmentObject(model.store).environmentObject(model.lock)
        panel.contentView = FirstClickHostingView(rootView: root)
        let corner = topLeft()
        top = corner.y
        panel.setFrame(NSRect(x: corner.x, y: top - height, width: Self.width, height: height), display: true)
        panel.makeKeyAndOrderFront(nil)
        openedAt = .now
        startMonitoring()
        model.lock.panelOpened()
    }

    func close() {
        guard panel.isVisible else { return }
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        model.stopCamera()
        panel.orderOut(nil)
        panel.contentView = nil // stops timers and the camera
        model.reset()
        model.lock.panelClosed()
        if NSApp.isActive { previousApp?.activate() }
        previousApp = nil
    }

    private var iconFrame: NSRect? {
        guard let button = item.button, let window = button.window else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    /// The clickable area is the full height of the menu bar, taller than the icon itself.
    private var isMouseOverIcon: Bool {
        guard let icon = iconFrame, let screen = NSScreen.screens.first(where: { $0.frame.intersects(icon) }) else { return false }
        let mouse = NSEvent.mouseLocation
        // An auto-hiding menu bar isn't excluded from visibleFrame, so fall back to the icon.
        let bottom = min(icon.minY, screen.visibleFrame.maxY)
        return mouse.x >= icon.minX - 4 && mouse.x <= icon.maxX + 4 && mouse.y >= bottom && mouse.y <= screen.frame.maxY
    }

    private func resize(to newHeight: CGFloat) {
        guard newHeight > 0, newHeight != height else { return }
        height = newHeight
        if panel.isVisible {
            panel.setFrame(NSRect(x: panel.frame.minX, y: top - height, width: Self.width, height: height), display: true)
        }
    }

    private func topLeft() -> NSPoint {
        let mouseScreen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
        let icon = iconFrame
        let screen = NSScreen.screens.first { s in icon.map { s.frame.intersects($0) } ?? false } ?? mouseScreen ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return .zero }
        // If the icon is hidden, such as behind the notch, use the top right corner.
        let center = icon.map(\.midX) ?? area.maxX
        let x = min(max(center - Self.width / 2, area.minX + 4), area.maxX - Self.width - 4)
        return NSPoint(x: x.rounded(), y: area.maxY - 2)
    }

    // MARK: Input

    private func startMonitoring() {
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        if let outside = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.clickedOutside() }
        }) { monitors.append(outside) }
        if let keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            nonisolated(unsafe) let event = event // local monitors always run on the main thread
            let handled = MainActor.assumeIsolated {
                guard let self, event.window === self.panel else { return false }
                return self.handle(event)
            }
            return handled ? nil : event
        }) { monitors.append(keys) }
    }

    private func clickedOutside() {
        if isMouseOverIcon || Date.now.timeIntervalSince(openedAt) < Self.sameClick { return } // handled by clicked()
        if model.lock.isSystemAlertOpen || model.staysOpen || model.dialog != nil { return }
        close()
        closedByClick = .now
    }

    private func handle(_ event: NSEvent) -> Bool {
        let editor = panel.firstResponder as? NSTextView
        if editor?.hasMarkedText() == true { return false } // mid-composition in an input method
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = Int(event.keyCode)

        if flags == .command || flags == [.command, .shift] {
            // `characters` stays Latin with Command held, even on layouts such as Cyrillic.
            return handleCommand(event.characters?.lowercased() ?? "", shift: flags.contains(.shift))
        }
        if let dialog = model.dialog {
            if key == kVK_Escape { model.dialog = nil; return true }
            if key == kVK_Return || key == kVK_ANSI_KeypadEnter {
                if !dialog.needsClick, !event.isARepeat { model.dialog = nil; dialog.action() }
                return true
            }
            return false // the screen behind is disabled, so Tab and Space reach the buttons
        }
        if model.isConfirmingIdentity {
            if key == kVK_Escape { model.lock.cancelAuthentication(); return true }
            return false
        }
        if model.lock.isLocked {
            if key == kVK_Escape { close(); return true }
            if key == kVK_Return { Task { await model.lock.unlock() }; return true }
            return false
        }
        if key == kVK_Escape {
            if model.screen != .list { model.goBack() }
            else if model.isArranging { model.isArranging = false }
            else if !model.search.isEmpty { model.search = "" } else { close() }
            return true
        }
        if model.isChoosingHowToAdd {
            switch key {
            case kVK_DownArrow: model.moveAddChoice(by: 1)
            case kVK_UpArrow: model.moveAddChoice(by: -1)
            case kVK_Return, kVK_ANSI_KeypadEnter: if !event.isARepeat { model.choose(model.addChoice) }
            default: return false
            }
            return true
        }
        guard model.screen == .list else { return false }
        switch key {
        case kVK_DownArrow, kVK_UpArrow:
            let step = key == kVK_DownArrow ? 1 : -1
            if flags == .option, let id = model.selection { model.reorder(id, by: step, isRepeat: event.isARepeat) } else { model.moveSelection(by: step) }
            return true
        case kVK_Return, kVK_ANSI_KeypadEnter:
            guard !event.isARepeat, let account = model.matches.first(where: { $0.id == model.selection }) else { return true }
            if model.isArranging { model.screen = .edit(account.id) } else { model.use(account) }
            return true
        default: return false
        }
    }

    /// There is no menu bar menu, so the usual shortcuts are wired up here.
    private func handleCommand(_ key: String, shift: Bool) -> Bool {
        let unlocked = !model.lock.isLocked && !model.isBlocked
        switch key {
        case "q": NSApp.terminate(nil)
        case "w": close()
        case "n" where unlocked: model.screen = .add
        case "," where unlocked: model.screen = .settings
        case "?" where unlocked: model.screen = .help
        case "/" where unlocked && shift: model.screen = .help // Command-? on layouts that report "/"
        case "v" where unlocked && [.list, .add].contains(model.screen) && model.pasteImport(): break
        case "v": NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil)
        case "c": NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil)
        case "x": NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: nil)
        case "a": NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
        case "z": NSApp.sendAction(Selector((shift ? "redo:" : "undo:")), to: nil, from: nil)
        default: return false
        }
        return true
    }
}

/// Lets the first click act even when another app is in front.
private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Control-Option-A from any app. Carbon hot keys need no Accessibility permission.
@MainActor
final class HotKey {
    static let shared = HotKey()
    static let defaultsKey = "hotKeyEnabled"
    var action: () -> Void = {}
    private var reference: EventHotKeyRef?
    private var handlerInstalled = false

    /// Returns false if the shortcut is on but another app already owns it.
    @discardableResult
    func update() -> Bool {
        let enabled = UserDefaults.standard.object(forKey: Self.defaultsKey) as? Bool ?? true
        if let reference { UnregisterEventHotKey(reference); self.reference = nil }
        guard enabled else { return true }
        if !handlerInstalled {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                MainActor.assumeIsolated { HotKey.shared.action() }
                return noErr
            }, 1, &spec, nil, nil)
            handlerInstalled = true
        }
        return RegisterEventHotKey(UInt32(kVK_ANSI_A), UInt32(controlKey | optionKey),
                            EventHotKeyID(signature: 0x4157_5754, id: 1), GetApplicationEventTarget(), 0, &reference) == noErr
    }
}
