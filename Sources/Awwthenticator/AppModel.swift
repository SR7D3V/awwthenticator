import AuthCore
import Combine
import SwiftUI
import UniformTypeIdentifiers

enum Screen: Equatable {
    case list, add, camera, manual, settings, export, help
    case edit(UUID)

    var title: String {
        switch self {
        case .list: "Awwthenticator"
        case .add: "Add account"
        case .camera: "Scan QR code"
        case .manual: "Enter setup key"
        case .settings: "Settings"
        case .export: "Export accounts"
        case .help: "Help"
        case .edit: "Edit account"
        }
    }

    /// Screens that stay open while you click elsewhere, such as to copy a key from a site.
    var staysOpen: Bool { [.add, .camera, .manual].contains(self) }
}

enum AddChoice: Int, CaseIterable { case screen, camera, image, key }

struct Dialog {
    var title: String
    var message: String
    var confirm = "OK"
    var cancel: String?
    var isDanger = false
    /// Return alone must not accept these: they delete something, or came from outside the app.
    var needsClick = false
    var isProblem = false
    var action: () -> Void = {}
}

@MainActor
final class AppModel: ObservableObject {
    let store: AccountStore
    let lock: LockController
    /// Set by PanelController.
    var showPanel: () -> Void = {}
    var closePanel: () -> Void = {}
    var resizePanel: (CGFloat) -> Void = { _ in }

    @Published var screen = Screen.list
    @Published var dialog: Dialog? { didSet { if dialog != nil { showPanel() } } }
    @Published var search = "" { didSet { if search != oldValue { selection = matches.first?.id } } }
    @Published var selection: UUID?
    @Published private(set) var status: String?
    @Published private(set) var isHappy = false
    @Published private(set) var copied: UUID?
    /// Counter-based codes shown since the panel opened.
    @Published private(set) var counterCodes: [UUID: String] = [:]
    @Published private(set) var coolingDown: Set<UUID> = []

    /// The account being reordered right now. `token` changes on every key press.
    struct Push: Equatable {
        let id: UUID
        /// -1 up, 1 down.
        let step: Int
        /// It was already at the top or bottom.
        let blocked: Bool
        let token: Int
    }
    @Published private(set) var push: Push?
    /// The list shows arrows for moving accounts, and clicking a row opens its details.
    @Published var isArranging = false { didSet { if isArranging { search = "" } } }
    private var pushCount = 0
    private var pushEnd: Task<Void, Never>?

    /// Stops the camera at once when the panel closes. Set while the camera screen is open.
    var stopCamera: () -> Void = {}
    /// The highlighted choice on the add screen.
    @Published var addChoice = AddChoice.screen
    /// A link or image opened while locked, handled after unlocking.
    private var queued: (() -> Void)?
    private var statusTask: Task<Void, Never>?
    private var lockWatcher: AnyCancellable?

    init() {
        var vault: Vault = KeychainVault()
        var isDemo = false
        #if DEBUG
        if CommandLine.arguments.contains("--demo") { vault = MemoryVault(Demo.accounts); isDemo = true }
        #endif
        lock = LockController(demo: isDemo)
        store = AccountStore(vault: vault)
        lockWatcher = lock.$isLocked.removeDuplicates().sink { [weak self] locked in
            guard let self else { return }
            if locked {
                reset()
            } else if let next = queued {
                queued = nil
                Task { next() }
            }
        }
    }

    var matches: [OTPAccount] {
        let query = search.trimmingCharacters(in: .whitespaces)
        return query.isEmpty ? store.accounts : store.accounts.filter { $0.label.localizedStandardContains(query) }
    }

    /// Touch ID is being asked for over an unlocked screen, such as before exporting.
    var isConfirmingIdentity: Bool { lock.touchID != nil && !lock.isLocked }

    /// Something is in front of the current screen.
    var isBlocked: Bool { dialog != nil || isConfirmingIdentity }

    /// The add choices show on their own screen, and on the list while it's empty.
    var isChoosingHowToAdd: Bool { screen == .add || (screen == .list && store.accounts.isEmpty && store.loadError == nil) }

    /// Adding often means clicking around in other apps, so the panel waits.
    var staysOpen: Bool { screen.staysOpen || isChoosingHowToAdd }

    func choose(_ choice: AddChoice) {
        addChoice = choice
        switch choice {
        case .screen: scanScreen()
        case .camera: screen = .camera
        case .image: chooseImage()
        case .key: screen = .manual
        }
    }

    func moveAddChoice(by step: Int) {
        addChoice = AddChoice(rawValue: addChoice.rawValue + step) ?? addChoice
    }

    /// Back to a fresh list, so the next open always starts the same way.
    func reset() {
        screen = .list
        dialog = nil
        search = ""
        selection = store.accounts.first?.id
        status = nil
        isHappy = false
        copied = nil
        counterCodes = [:]
        addChoice = .screen
        pushEnd?.cancel()
        push = nil
        isArranging = false
    }

    func goBack() {
        screen = [.camera, .manual].contains(screen) ? .add : [.export, .help].contains(screen) ? .settings : .list
    }

    // MARK: Feedback

    func say(_ text: String, happy: Bool = true) {
        statusTask?.cancel()
        status = text
        isHappy = happy
        AccessibilityNotification.Announcement(text).post()
        statusTask = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { status = nil; isHappy = false }
        }
    }

    func show(_ error: Error, title: String) { problem(title, error.localizedDescription) }

    func problem(_ title: String, _ message: String) {
        dialog = Dialog(title: title, message: message, isProblem: true)
    }

    // MARK: Using codes

    /// What Return or a click does: copy the code, or make one for counter-based accounts.
    func use(_ account: OTPAccount) {
        selection = account.id
        guard copied == nil else { return }
        if account.type == .totp { copy(account.code(at: .now), from: account) }
        else if let code = counterCodes[account.id] { copy(code, from: account) }
        else { generate(account) }
    }

    private func copy(_ code: String, from account: OTPAccount) {
        let board = NSPasteboard.general
        board.clearContents()
        // Ask clipboard-history apps not to keep the code.
        board.declareTypes([.string, NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")], owner: nil)
        board.setString(code, forType: .string)
        copied = account.id
        say("Copied")
        // Long enough to see it worked, short enough not to wait.
        Task {
            try? await Task.sleep(for: .milliseconds(650))
            if copied == account.id { copied = nil; closePanel() }
        }
    }

    func generate(_ account: OTPAccount) {
        guard !coolingDown.contains(account.id) else { return }
        do { counterCodes[account.id] = try store.nextCode(account.id) } catch { show(error, title: "Couldn't generate code"); return }
        // Each press uses up a code, so ignore accidental repeats.
        coolingDown.insert(account.id)
        Task { try? await Task.sleep(for: .seconds(3)); coolingDown.remove(account.id) }
    }

    func moveSelection(by step: Int) {
        let list = matches
        guard !list.isEmpty else { return }
        let current = list.firstIndex { $0.id == selection } ?? (step > 0 ? -1 : list.count)
        selection = list[min(max(current + step, 0), list.count - 1)].id
    }

    /// Moves an account one place. Also shows the cat pushing it, or bumping its head at either end.
    func reorder(_ id: UUID, by step: Int, isRepeat: Bool = false) {
        guard let i = store.accounts.firstIndex(where: { $0.id == id }) else { return }
        guard search.isEmpty else { say("Clear search to reorder", happy: false); return }
        let blocked = !store.accounts.indices.contains(i + step)
        // Holding the key at an end would restart the bump over and over.
        if blocked, isRepeat, push?.id == id { return }
        let motion: Animation? = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            ? nil : .spring(response: 0.3, dampingFraction: 0.72)
        do {
            try withAnimation(motion) {
                if !blocked { try store.move(from: [i], to: step > 0 ? i + 2 : i - 1) }
                pushCount += 1
                push = Push(id: id, step: step, blocked: blocked, token: pushCount)
            }
        } catch { show(error, title: "Couldn't reorder"); return }
        AccessibilityNotification.Announcement(
            blocked ? "Already at the \(step < 0 ? "top" : "bottom")" : "Moved to \(i + step + 1) of \(store.accounts.count)"
        ).post()
        pushEnd?.cancel()
        pushEnd = Task {
            try? await Task.sleep(for: .milliseconds(blocked ? 1000 : 750))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.15)) { push = nil }
        }
    }

    /// Removing can lock someone out of a site, so it takes a click on Yes and then Touch ID or the Mac password.
    /// No, or cancelling either step, keeps the account.
    func askToRemove(_ account: OTPAccount) {
        dialog = Dialog(
            title: "Remove \(account.label)?",
            message: "Turn off two-factor on the site first, or you may lose access.",
            confirm: "Yes", cancel: "No", isDanger: true, needsClick: true
        ) { [self] in
            Task {
                do {
                    try await lock.authenticate(reason: "remove \(account.label)")
                } catch {
                    if !LockController.isCancel(error) { show(error, title: "Couldn't verify identity") }
                    return
                }
                guard !lock.isLocked else { return }
                do {
                    try store.remove(account.id)
                    screen = .list
                    selection = store.accounts.first?.id
                    say("Removed \(account.label)", happy: false)
                } catch { show(error, title: "Couldn't remove") }
            }
        }
    }

    /// Puts an account at a new place, from a drop in the list.
    func move(_ id: UUID, to index: Int) {
        guard let i = store.accounts.firstIndex(where: { $0.id == id }), i != index else { return }
        do { try store.move(from: [i], to: index > i ? index + 1 : index) } catch { show(error, title: "Couldn't reorder"); return }
        AccessibilityNotification.Announcement("Moved to \(index + 1) of \(store.accounts.count)").post()
    }

    // MARK: Adding accounts

    /// Saves parsed accounts and says what happened.
    @discardableResult
    func save(_ result: OTPImport, returnToList: Bool = true) throws -> String {
        let before = Set(store.accounts.map(\.id))
        let added = try store.add(result.accounts)
        var text: String
        if result.accounts.count == 1, let only = result.accounts.first {
            text = added == 1 ? "Added \(only.label)" : "\(only.label) already exists"
        } else if added == 0, !result.accounts.isEmpty {
            text = "Accounts already exist"
        } else {
            text = "Added \(added) account\(added == 1 ? "" : "s")"
        }
        if result.skipped > 0 { text += ", \(result.skipped) skipped" }
        if returnToList {
            search = ""
            screen = .list
            selection = store.accounts.first { !before.contains($0.id) }?.id ?? selection
            showPanel()
        }
        say(text)
        return text
    }

    /// Links can be opened by any website, so always confirm before saving.
    func openLink(_ link: String) {
        if lock.isLocked { queued = { [weak self] in self?.openLink(link) }; showPanel(); return }
        do {
            let result = try OTPLink.parse(link)
            let what = result.accounts.count == 1 ? result.accounts[0].label : "\(result.accounts.count) accounts"
            dialog = Dialog(title: "Add account?", message: "\(what), from a link. Cancel if you don't recognize it.",
                            confirm: "Add", cancel: "Cancel", needsClick: true) { [self] in
                do { try save(result) } catch { show(error, title: "Couldn't save") }
            }
        } catch { show(error, title: "Couldn't add account") }
    }

    private func importPayloads(_ payloads: [String]) {
        guard !lock.isLocked else { return }
        guard !payloads.isEmpty else {
            problem("No QR code found", "Make sure the entire code is visible.")
            return
        }
        var combined = OTPImport(accounts: [])
        var firstError: Error?
        for payload in payloads {
            do {
                let result = try OTPLink.parse(payload)
                combined.accounts += result.accounts
                combined.skipped += result.skipped
                combined.batch = result.batch ?? combined.batch
            } catch { firstError = firstError ?? error }
        }
        if combined.accounts.isEmpty, combined.skipped == 0, let firstError {
            show(firstError, title: "Couldn't add account")
            return
        }
        do {
            let text = try save(combined)
            if let batch = combined.batch, payloads.count < batch.count {
                dialog = Dialog(title: text, message: "Code \(batch.index + 1) of \(batch.count). Add the rest.")
            }
        } catch { show(error, title: "Couldn't save") }
    }

    func importImage(_ image: CGImage) {
        Task { importPayloads(await QRCode.read(image)) }
    }

    func importImage(at url: URL) {
        if lock.isLocked { queued = { [weak self] in self?.importImage(at: url) }; showPanel(); return }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let image = NSImage(contentsOf: url)?.cg else {
            problem("Couldn't open file", "Choose a QR code image.")
            return
        }
        importImage(image)
    }

    func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .pdf]
        panel.message = "Choose a QR code image"
        NSApp.activate()
        if panel.runModal() == .OK, let url = panel.url { importImage(at: url) } else { showPanel() }
    }

    /// Handles Command-V when the clipboard holds a QR image or an otpauth link.
    /// Returns false for ordinary text so it can be pasted normally.
    func pasteImport() -> Bool {
        let board = NSPasteboard.general
        if let text = board.string(forType: .string) {
            guard OTPLink.isOTPLink(text) else { return false }
            importPayloads([text])
            return true
        }
        guard let image = NSImage(pasteboard: board)?.cg else { return false }
        importImage(image)
        return true
    }

    func scanScreen() {
        say("Scanning…", happy: false)
        Task {
            do {
                var payloads: [String] = []
                for image in try await ScreenCapture.allDisplays() {
                    for p in await QRCode.read(image) where !payloads.contains(p) { payloads.append(p) }
                }
                // A screen can show unrelated QR codes; prefer the authenticator ones.
                let otp = payloads.filter(OTPLink.isOTPLink)
                importPayloads(otp.isEmpty ? payloads : otp)
            } catch ScreenCapture.Failure.notPermitted {
                dialog = Dialog(
                    title: "Screen access required",
                    message: "Allow it in Screen & System Audio Recording, then reopen the app.",
                    confirm: "Open Settings", cancel: "Cancel", isProblem: true) { openSettings("Privacy_ScreenCapture") }
            } catch { show(error, title: "Couldn't scan screen") }
        }
    }

    // MARK: Transfer

    func beginExport() {
        guard store.accounts.contains(where: Migration.canExport) else {
            problem("Nothing to export", "No supported accounts.")
            return
        }
        Task {
            do {
                try await lock.authenticate(reason: "export your accounts")
                if !lock.isLocked { screen = .export; showPanel() }
            } catch { if !LockController.isCancel(error) { show(error, title: "Couldn't verify identity") } }
        }
    }
}

func openSettings(_ pane: String) {
    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
}

#if DEBUG
enum Demo {
    static let accounts: [OTPAccount] = [
        OTPAccount(issuer: "GitHub", name: "demo@example.com", secret: Data("demo-secret-01".utf8)),
        OTPAccount(issuer: "Google", name: "demo@example.com", secret: Data("demo-secret-02".utf8)),
        OTPAccount(issuer: "Bank", name: "Savings", secret: Data("demo-secret-03".utf8), digits: 8, period: 60),
        OTPAccount(issuer: "Old VPN", name: "demo", secret: Data("demo-secret-04".utf8), type: .hotp),
        OTPAccount(issuer: "Work", name: "demo@example.com", secret: Data("demo-secret-05".utf8)),
        // Long enough to scroll, and enough accounts that the list scrolls too.
        OTPAccount(issuer: "University", name: "firstname.lastname@students.example.edu", secret: Data("demo-secret-06".utf8)),
        OTPAccount(issuer: "Chat", name: "demo@example.com", secret: Data("demo-secret-07".utf8)),
    ]
}
#endif
