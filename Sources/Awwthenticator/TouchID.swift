import AppKit
import LocalAuthentication
import LocalAuthenticationEmbeddedUI
import SwiftUI

/// One Touch ID prompt shown inside the panel instead of in a system alert.
@MainActor
final class TouchIDRequest: Identifiable {
    /// Also accepts an Apple Watch, if one is set up to unlock this Mac.
    static let policy = LAPolicy.deviceOwnerAuthenticationWithBiometricsOrWatch

    let context: LAContext
    let reason: String
    private var continuation: CheckedContinuation<Void, Error>?
    private var hasStarted = false

    init(context: LAContext, reason: String) {
        self.context = context
        self.reason = reason
    }

    /// Waits for a result. `present` must put a `TouchIDView` for this request on screen.
    func run(present: () -> Void) async throws {
        try await withCheckedThrowingContinuation {
            continuation = $0
            present()
        }
    }

    /// Called once the view is in a window. Starting sooner would bring up the system alert.
    fileprivate func start() {
        guard !hasStarted, continuation != nil else { return }
        hasStarted = true
        Task {
            do {
                let passed = try await context.evaluatePolicy(Self.policy, localizedReason: reason)
                finish(passed ? nil : LAError(.authenticationFailed))
            } catch { finish(error) }
        }
    }

    func usePassword() { stop(LAError(.userFallback)) }
    func cancel() { stop(LAError(.appCancel)) }

    private func stop(_ error: LAError) {
        finish(error)
        context.invalidate()
    }

    /// Only the first result counts.
    private func finish(_ error: Error?) {
        guard let continuation else { return }
        self.continuation = nil
        if let error { continuation.resume(throwing: error) } else { continuation.resume() }
    }
}

/// Apple's Touch ID icon, which reacts to the sensor.
struct TouchIDView: NSViewRepresentable {
    static let size: CGFloat = 64
    let request: TouchIDRequest

    func makeNSView(context: Context) -> NSView { Container(request) }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class Container: NSView {
        private let request: TouchIDRequest

        init(_ request: TouchIDRequest) {
            self.request = request
            super.init(frame: .zero)
            let icon = LAAuthenticationView(context: request.context, controlSize: .regular)
            icon.translatesAutoresizingMaskIntoConstraints = false
            addSubview(icon)
            NSLayoutConstraint.activate([
                icon.centerXAnchor.constraint(equalTo: centerXAnchor),
                icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            ])
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            DispatchQueue.main.async { [request] in request.start() }
        }
    }
}
