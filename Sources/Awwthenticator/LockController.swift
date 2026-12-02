import AppKit
import LocalAuthentication

/// The "privacy screen": hides codes behind Touch ID or the Mac password.
/// Codes only show in the panel, so the lock follows the panel opening and closing.
@MainActor
final class LockController: ObservableObject {
    @Published private(set) var isLocked: Bool
    @Published private(set) var isEnabled: Bool
    @Published private(set) var errorText: String?
    @Published var timeout: Int { didSet { UserDefaults.standard.set(timeout, forKey: "lockTimeout") } }
    private(set) var isAuthenticating = false
    /// Gives the panel the keyboard back after the system dialog closes.
    var onAuthenticated: () -> Void = {}

    private let isDemo: Bool
    private var isPanelOpen = false
    private var lockTask: Task<Void, Never>?

    init(demo: Bool, demoLocked: Bool) {
        isDemo = demo
        let enabled = demo ? demoLocked : UserDefaults.standard.bool(forKey: "lockEnabled")
        isEnabled = enabled
        isLocked = enabled
        timeout = UserDefaults.standard.integer(forKey: "lockTimeout")
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.lock() }
            }
        }
        watchScreenLock()
    }

    /// Locking the Mac by hand doesn't always sleep the screen.
    private func watchScreenLock() {
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.lock() }
        }
    }

    func panelOpened() {
        isPanelOpen = true
        lockTask?.cancel()
        if isLocked, !isDemo { Task { await unlock() } }
    }

    func panelClosed() {
        isPanelOpen = false
        guard isEnabled, !isLocked else { return }
        lockTask?.cancel()
        if timeout == 0 { lock(); return }
        lockTask = Task {
            try? await Task.sleep(for: .seconds(timeout))
            if !Task.isCancelled { lock() }
        }
    }

    func lock() {
        guard isEnabled else { return }
        lockTask?.cancel()
        isLocked = true
    }

    func unlock() async {
        guard isLocked, !isAuthenticating else { return }
        do {
            try await authenticate(reason: "show your codes")
            // Closing the panel during the prompt means the person changed their mind.
            guard isPanelOpen else { return }
            errorText = nil
            isLocked = false
        } catch { errorText = Self.isCancel(error) ? nil : error.localizedDescription }
    }

    /// Turning the lock on or off both need proof that the person can unlock it.
    func setEnabled(_ enabled: Bool) async throws {
        try await authenticate(reason: "change the lock setting")
        isEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "lockEnabled")
    }

    func authenticate(reason: String) async throws {
        guard !isAuthenticating else { throw LAError(.appCancel) } // one prompt at a time
        isAuthenticating = true
        defer {
            isAuthenticating = false
            if isPanelOpen { onAuthenticated() }
        }
        try await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
    }

    nonisolated static func isCancel(_ error: Error) -> Bool {
        [.userCancel, .appCancel, .systemCancel].contains((error as? LAError)?.code)
    }
}
