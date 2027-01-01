import AuthCore
import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: AccountStore
    @EnvironmentObject private var lock: LockController
    @State private var dropping = false

    private let frameTop: CGFloat = 40

    var body: some View {
        ZStack(alignment: .top) {
            window.padding(.top, frameTop).padding(.horizontal, 8).padding(.bottom, 8)
            Mascot()
        }
        .frame(width: PanelController.width)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { model.resizePanel(proxy.size.height) }
                    .onChange(of: proxy.size.height) { _, height in model.resizePanel(height) }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .font(.body8).lineSpacing(6).foregroundStyle(Color.ink).tint(.rose)
        .onDrop(of: [.fileURL, .image], isTargeted: $dropping) { providers in
            guard !lock.isLocked, let provider = providers.first else { return false }
            guard provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) else {
                // Browsers hand over the picture itself instead of a file.
                _ = provider.loadDataRepresentation(for: .image) { data, _ in
                    guard let data else { return }
                    Task { @MainActor in
                        if let image = NSImage(data: data)?.cg { model.importImage(image) }
                        else { model.problem("Couldn't read image", "Paste a screenshot instead.") }
                    }
                }
                return true
            }
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url { Task { @MainActor in model.importImage(at: url) } }
            }
            return true
        }
    }

    private var window: some View {
        VStack(spacing: 0) {
            titleBar
            ZStack(alignment: .top) {
                Group {
                    if lock.isLocked { LockView() }
                    else if let error = store.loadError { LoadFailureView(error: error) }
                    else { screen }
                }
                // Invisible copy, so a short screen grows to fit the dialog.
                if let dialog = model.dialog { DialogBox(dialog: dialog).hidden() }
                else if model.isConfirmingIdentity, let request = lock.touchID { TouchIDBox(request: request, isLive: false).hidden() }
            }
            .disabled(model.isBlocked).accessibilityHidden(model.isBlocked)
            .frame(maxWidth: .infinity)
            .background(dropping ? Color.gold : .cream)
            .overlay {
                if let dialog = model.dialog { Modal { DialogBox(dialog: dialog) } }
                else if model.isConfirmingIdentity, let request = lock.touchID { Modal { TouchIDBox(request: request, isLive: true) } }
            }
            .clipShape(PixelRect(unit: 3, steps: 1))
            .padding(3)
            .background(PixelRect(unit: 3).fill(Color.ink))
            .padding(.horizontal, Grid.frame - 3)
            footer
        }
        .background {
            ZStack {
                PixelRect(unit: 3, steps: 3).fill(Color.ink.opacity(0.45)).offset(x: 5, y: 5)
                PixelRect(unit: 3, steps: 3).fill(Color.ink)
                PixelRect(unit: 3, steps: 2).inset(by: 3).fill(Color.cream)
                PixelRect(unit: 3, steps: 2).inset(by: 6).fill(Color.pink)
            }
        }
    }

    private var titleBar: some View {
        HStack(spacing: 8) {
            if !lock.isLocked, model.screen != .list {
                IconButton(icon: PixelArt.back, label: "Back") { model.goBack() }.disabled(model.isBlocked)
            } else {
                Sprite(rows: PixelArt.heart)
            }
            Text(lock.isLocked ? "Awwthenticator" : model.screen.title).font(.body8).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if !lock.isLocked, model.screen == .list {
                IconButton(icon: PixelArt.gear, label: "Settings") { model.screen = .settings }.disabled(model.isBlocked)
            }
            IconButton(icon: PixelArt.close, label: "Close") { model.closePanel() }
        }
        .padding(.horizontal, Grid.edge).padding(.top, 15).padding(.bottom, 9)
    }

    @ViewBuilder private var footer: some View {
        let text = model.status ?? hint
        if text.isEmpty {
            Color.clear.frame(height: Grid.frame - 3)
        } else {
            HStack(spacing: 8) {
                Sprite(rows: PixelArt.star)
                Text(text).font(.small8).lineLimit(1).truncationMode(.middle).help(text)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Grid.edge).frame(height: 36).padding(.bottom, 6)
        }
    }

    /// Only shown where the screen doesn't already say it.
    private var hint: String {
        if lock.isLocked { return "" }
        switch model.screen {
        case .list:
            if store.accounts.isEmpty { return "Paste or drop an image" }
            if model.matches.isEmpty { return "" }
            return model.isArranging ? "Drag to reorder, click to rename" : "Press Return to copy"
        case .add: return "Paste or drop an image"
        case .export: return "Don't share this code"
        case .camera, .manual, .settings, .edit, .help: return ""
        }
    }

    @ViewBuilder private var screen: some View {
        switch model.screen {
        case .list: if store.accounts.isEmpty { AddView(isFirst: true) } else { ListView() }
        case .add: AddView(isFirst: false)
        case .camera: CameraView()
        case .manual: ManualView()
        case .settings: SettingsView()
        case .export: ExportView(accounts: store.accounts)
        case .help: HelpView()
        case .edit(let id): if let account = store.accounts.first(where: { $0.id == id }) { EditView(account: account) }
        }
    }
}

/// The lock-cat sitting on the window. It shows how things are going.
struct Mascot: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var lock: LockController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var blinking = false

    private var mood: PixelArt.Mood {
        if lock.isLocked { return .asleep }
        if model.dialog?.isProblem == true || model.dialog?.isDanger == true { return .worried }
        if model.isHappy { return .happy }
        return blinking ? .blink : .awake
    }

    var body: some View {
        Sprite(rows: PixelArt.cat(mood))
            .offset(y: model.isHappy && !reduceMotion ? -4 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: model.isHappy)
            .padding(.top, 4)
            .allowsHitTesting(false)
            .task {
                while !reduceMotion, !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(.random(in: 2.5...6)))
                    blinking = true
                    try? await Task.sleep(for: .milliseconds(140))
                    blinking = false
                }
            }
    }
}

/// Dims the screen behind a box.
private struct Modal<Box: View>: View {
    @ViewBuilder let box: Box

    var body: some View {
        ZStack {
            Color.ink.opacity(0.45)
            box
        }
        .accessibilityAddTraits(.isModal)
    }
}

private struct DialogBox: View {
    let dialog: Dialog
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: Grid.item) {
            Text(dialog.title).font(.body8).fixedSize(horizontal: false, vertical: true)
            Text(dialog.message).font(.small8).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Grid.item) {
                Spacer()
                if let cancel = dialog.cancel { Button(cancel) { model.dialog = nil }.buttonStyle(PixelButtonStyle()) }
                Button(dialog.confirm) { model.dialog = nil; dialog.action() }
                    .buttonStyle(PixelButtonStyle(kind: dialog.isDanger ? .danger : .primary))
            }
            .padding(.top, 4)
        }
        .modalBox()
    }
}

/// Asks for Touch ID before something sensitive. The copy used for sizing isn't live.
private struct TouchIDBox: View {
    let request: TouchIDRequest
    let isLive: Bool
    @EnvironmentObject private var lock: LockController

    var body: some View {
        VStack(spacing: Grid.group) {
            Text("Touch ID to \(request.reason)").font(.body8).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Group {
                if isLive { TouchIDView(request: request).id(request.id) } else { Color.clear }
            }
            .frame(width: TouchIDView.size, height: TouchIDView.size)
            HStack(spacing: Grid.item) {
                Button { lock.cancelAuthentication() } label: { Text("Cancel").frame(maxWidth: .infinity) }
                Button { request.usePassword() } label: { Text("Use password").fixedSize() }
            }
            .buttonStyle(PixelButtonStyle())
        }
        .frame(maxWidth: .infinity)
        .modalBox()
    }
}

private extension View {
    func modalBox() -> some View {
        padding(Grid.gutter).pixelBox(.cream, unit: 3)
            .background(PixelRect(unit: 3).fill(Color.ink).offset(x: 4, y: 4))
            .padding(Grid.gutter)
    }
}

struct LockView: View {
    @EnvironmentObject private var lock: LockController

    var body: some View {
        VStack(spacing: Grid.group) {
            Sprite(rows: PixelArt.cat(.asleep), pixel: 4)
            Text(lock.touchID == nil ? "Locked" : "Touch ID to unlock").font(.title8)
            if let error = lock.errorText { Text(error).font(.small8).foregroundStyle(Color.rose).multilineTextAlignment(.center) }
            if let request = lock.touchID {
                TouchIDView(request: request).id(request.id).frame(width: TouchIDView.size, height: TouchIDView.size)
                Button { request.usePassword() } label: { Text("Use password").frame(maxWidth: .infinity) }
                    .buttonStyle(PixelButtonStyle())
            } else {
                Button { Task { await lock.unlock() } } label: { Text("Unlock").frame(maxWidth: .infinity) }
                    .buttonStyle(PixelButtonStyle(kind: .primary))
            }
        }
        .padding(.horizontal, Grid.gutter).padding(.top, 32).padding(.bottom, Grid.gutter)
    }
}

struct LoadFailureView: View {
    let error: String
    @EnvironmentObject private var store: AccountStore

    var body: some View {
        VStack(alignment: .leading, spacing: Grid.group) {
            Text("Couldn't load accounts").font(.title8).fixedSize(horizontal: false, vertical: true)
            Text("Allow Keychain access, then try again.\n\n\(error)").font(.small8).fixedSize(horizontal: false, vertical: true)
            Button { store.reload() } label: { Text("Try again").frame(maxWidth: .infinity) }
                .buttonStyle(PixelButtonStyle(kind: .primary))
        }
        .padding(Grid.gutter)
    }
}
