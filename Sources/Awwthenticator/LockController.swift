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
    /// The Touch ID prompt to show in the panel.
    @Published private(set) var touchID: TouchIDRequest?
    private var systemAlert: LAContext?
    var isSystemAlertOpen: Bool { systemAlert != nil }
    private var isAuthenticating = false
    /// Gives the panel the keyboard back after the system dialog closes.
    var onAuthenticated: () -> Void = {}

    private var isPanelOpen = false
    private var lockTask: Task<Void, Never>?

    init(demo: Bool) {
        let enabled = !demo && UserDefaults.standard.bool(forKey: "lockEnabled")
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
        if isLocked { Task { await unlock() } }
    }

    func panelClosed() {
        isPanelOpen = false
        cancelAuthentication()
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
        cancelAuthentication()
        lockTask?.cancel()
        isLocked = true
    }

    func unlock() async {
        guard isLocked, !isAuthenticating else { return }
        errorText = nil
        do {
            try await authenticate(reason: "show your codes")
            // Closing the panel during the prompt means the person changed their mind.
            guard isPanelOpen else { return }
            isLocked = false
        } catch { errorText = Self.isCancel(error) ? nil : error.localizedDescription }
    }

    /// Turning the lock on or off both need proof that the person can unlock it.
    func setEnabled(_ enabled: Bool) async throws {
        try await authenticate(reason: "change the lock setting")
        isEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "lockEnabled")
    }

    /// Asks for Touch ID in the panel. The Mac password can only be entered in a
    /// system alert, so that appears if it's chosen or Touch ID isn't available.
    func authenticate(reason: String) async throws {
        guard !isAuthenticating else { throw LAError(.appCancel) } // one prompt at a time
        isAuthenticating = true
        defer {
            touchID = nil
            isAuthenticating = false
            if isPanelOpen { onAuthenticated() }
        }
        let context = LAContext()
        guard isPanelOpen, context.canEvaluatePolicy(TouchIDRequest.policy, error: nil) else {
            try await askInSystemAlert(reason: reason, passwordOnly: false)
            return
        }
        do {
            let request = TouchIDRequest(context: context, reason: reason)
            try await request.run { touchID = request }
        } catch let error as LAError where [.userFallback, .biometryLockout, .biometryNotAvailable].contains(error.code) {
            touchID = nil
            try await askInSystemAlert(reason: reason, passwordOnly: true)
        }
    }

    private func askInSystemAlert(reason: String, passwordOnly: Bool) async throws {
        let context = LAContext()
        systemAlert = context
        defer { systemAlert = nil }
        let passed: Bool
        if passwordOnly, let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, .devicePasscode, nil) {
            passed = try await context.evaluateAccessControl(access, operation: .useItem, localizedReason: reason)
        } else {
            passed = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        }
        guard passed else { throw LAError(.authenticationFailed) }
    }

    func cancelAuthentication() {
        touchID?.cancel()
        systemAlert?.invalidate()
    }

    nonisolated static func isCancel(_ error: Error) -> Bool {
        [.userCancel, .appCancel, .systemCancel].contains((error as? LAError)?.code)
    }
}
