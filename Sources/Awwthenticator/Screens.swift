import AuthCore
import ServiceManagement
import SwiftUI

/// The four ways to add an account, as a game menu.
struct AddView: View {
    let isFirst: Bool
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: Grid.item) {
            if isFirst {
                Text("No accounts").font(.title8)
                Text("Find the QR code in a site's\ntwo-factor settings.").font(.small8)
                    .foregroundStyle(Color.inkSoft).fixedSize(horizontal: false, vertical: true).padding(.bottom, 4)
            }
            ForEach(AddChoice.allCases, id: \.self) { MenuOption(choice: $0) }
        }
        .padding(Grid.gutter)
    }
}

private struct MenuOption: View {
    let choice: AddChoice
    @EnvironmentObject private var model: AppModel

    private var content: (icon: [String], title: String) {
        switch choice {
        case .screen: (PixelArt.screen, "Scan screen")
        case .camera: (PixelArt.camera, "Scan with camera")
        case .image: (PixelArt.picture, "Choose image")
        case .key: (PixelArt.key, "Enter setup key")
        }
    }

    var body: some View {
        let isSelected = model.addChoice == choice
        Button { model.choose(choice) } label: {
            HStack(spacing: 14) {
                Sprite(rows: content.icon, pixel: 3, tint: .ink).frame(width: 30)
                Text(content.title).font(.body8)
                Spacer(minLength: 0)
                Sprite(rows: PixelArt.cursor, tint: .rose).opacity(isSelected ? 1 : 0)
            }
            .padding(.horizontal, 14).frame(height: 56)
            .pixelBox(isSelected ? .blush : .white)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { if $0 { model.addChoice = choice } }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct ManualView: View {
    @EnvironmentObject private var model: AppModel
    @State private var name = ""
    @State private var key = ""
    @State private var type = OTPType.totp
    @State private var algorithm = OTPAlgorithm.sha1
    @State private var digits = 6
    @State private var period = 30
    @State private var showMore = false
    @State private var error: String?
    @FocusState private var naming: Bool

    private var isLink: Bool { OTPLink.isOTPLink(key) }
    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canAdd: Bool { !key.isEmpty && (isLink || !trimmedName.isEmpty) }

    var body: some View {
        VStack(alignment: .leading, spacing: Grid.group) {
            PixelField(title: "Account name", prompt: "GitHub: me@example.com", text: $name, disabled: isLink).focused($naming)
            PixelField(title: "Setup key", prompt: "Key or otpauth:// link", text: $key)
            if let error { Text(error).font(.small8).foregroundStyle(Color.rose).fixedSize(horizontal: false, vertical: true) }
            else if isLink { Text("Details come from the link.").font(.small8).foregroundStyle(Color.inkSoft) }
            if !isLink {
                Button(showMore ? "Hide advanced" : "Advanced") { showMore.toggle() }
                    .buttonStyle(.plain).font(.small8).underline().foregroundStyle(Color.violet)
                if showMore {
                    PixelChoice(title: "Type", options: [("Time-based", OTPType.totp), ("Counter-based", .hotp)], selection: $type)
                    PixelChoice(title: "Digits", options: [("6", 6), ("7", 7), ("8", 8)], selection: $digits)
                    PixelChoice(title: "Algorithm", options: [("SHA1", OTPAlgorithm.sha1), ("SHA256", .sha256), ("SHA512", .sha512)], selection: $algorithm)
                    if type == .totp { PixelChoice(title: "Interval", options: [("15 sec", 15), ("30 sec", 30), ("60 sec", 60)], selection: $period) }
                }
            }
            Button { add() } label: { Text("Add account").frame(maxWidth: .infinity) }
                .buttonStyle(PixelButtonStyle(kind: .primary)).disabled(!canAdd)
        }
        .padding(Grid.gutter)
        .onAppear { naming = true }
        .onChange(of: key) { error = nil }
        .onSubmit { if canAdd { add() } }
    }

    private func add() {
        do {
            if isLink { try model.save(OTPLink.parse(key)); return }
            guard let secret = Base32.decode(key) else { error = "Use only A-Z and 2-7."; return }
            guard secret.count >= 10 else { error = "Setup key is too short."; return }
            // "GitHub: me" typed by hand reads the same as a scanned label.
            let parts = trimmedName.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            let split = parts.count == 2 && !parts[0].isEmpty && !parts[1].isEmpty
            try model.save(OTPImport(accounts: [OTPAccount(
                issuer: split ? parts[0] : "", name: split ? parts[1] : trimmedName, secret: secret,
                type: type, algorithm: algorithm, digits: digits, period: period)]))
        } catch { self.error = error.localizedDescription }
    }
}

struct EditView: View {
    let account: OTPAccount
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: AccountStore
    @State private var issuer: String
    @State private var name: String

    init(account: OTPAccount) {
        self.account = account
        _issuer = State(initialValue: account.issuer)
        _name = State(initialValue: account.name)
    }

    private var newIssuer: String { issuer.trimmingCharacters(in: .whitespaces) }
    private var newName: String { name.trimmingCharacters(in: .whitespaces) }
    private var canSave: Bool { !(newIssuer.isEmpty && newName.isEmpty) }

    var body: some View {
        VStack(alignment: .leading, spacing: Grid.group) {
            PixelField(title: "Service", prompt: "Optional", text: $issuer)
            PixelField(title: "Account", prompt: "Name or email", text: $name)
            HStack(spacing: Grid.item) {
                Button("Remove…") { model.askToRemove(account) }.buttonStyle(PixelButtonStyle())
                Button { save() } label: { Text("Save").frame(maxWidth: .infinity) }
                    .buttonStyle(PixelButtonStyle(kind: .primary)).disabled(!canSave)
            }
        }
        .padding(Grid.gutter)
        .onAppear { model.search = ""; model.selection = account.id }
        .onSubmit { if canSave { save() } }
    }

    private func save() {
        do {
            try store.rename(account.id, issuer: newIssuer, name: newName)
            model.screen = .list
            model.say("Saved")
        } catch { model.show(error, title: "Couldn't save") }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var lock: LockController
    @AppStorage(HotKey.defaultsKey) private var hotKeyOn = true
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: Grid.group) {
            PixelToggle(title: "Require unlock", detail: "Touch ID or password", isOn: lock.isEnabled) { on in
                Task {
                    do { try await lock.setEnabled(on) }
                    catch { if !LockController.isCancel(error) { model.show(error, title: "Couldn't update setting") } }
                }
            }
            if lock.isEnabled {
                PixelChoice(title: "Lock after", options: [("Now", 0), ("10 sec", 10), ("1 min", 60), ("10 min", 600)], selection: $lock.timeout)
            }
            DottedLine()
            PixelToggle(title: "Open at login", isOn: opensAtLogin, set: setLogin)
            PixelToggle(title: "Keyboard shortcut", detail: "Control-Option-A", isOn: hotKeyOn) { on in
                hotKeyOn = on
                if !HotKey.shared.update() {
                    hotKeyOn = false
                    model.problem("Shortcut unavailable", "Another app uses Control-Option-A.")
                }
            }
            DottedLine()
            Button { model.beginExport() } label: { Text("Export accounts").frame(maxWidth: .infinity) }.buttonStyle(PixelButtonStyle())
            Text("Keys are stored only on this Mac.")
                .font(.small8).foregroundStyle(Color.inkSoft).fixedSize(horizontal: false, vertical: true)
            DottedLine()
            HStack(spacing: Grid.item) {
                Button { model.screen = .help } label: { Text("Help").frame(maxWidth: .infinity) }.help("Help (⌘?)")
                Button { NSApp.terminate(nil) } label: { Text("Quit").frame(maxWidth: .infinity) }
            }
            .buttonStyle(PixelButtonStyle())
        }
        .padding(Grid.gutter)
    }

    private func setLogin(_ on: Bool) {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
        catch { model.show(error, title: "Couldn't update setting") }
        opensAtLogin = SMAppService.mainApp.status == .enabled
        if on, SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }
}

/// What the app can do, briefly, and every shortcut.
struct HelpView: View {
    private let topics: [(title: String, lines: [String])] = [
        ("Codes", [
            "Type to search. Up and Down choose an account.",
            "Return or a click copies the code and closes the window.",
            "Counter-based codes show Get code. Each press uses one up.",
            "Long names scroll so you can read them.",
        ]),
        ("Adding", [
            "Add scans your screen or the camera, opens an image, or takes a setup key.",
            "You can also paste a QR code image or a setup link, or drop an image on the window.",
        ]),
        ("Reordering and renaming", [
            "Press Edit, then drag an account by its grip.",
            "Click an account while editing to rename it.",
            "Option-Up and Option-Down move the chosen account. The cat helps.",
        ]),
        ("Removing", [
            "Edit, click the account, then Remove. Say Yes, then confirm with Touch ID or your password.",
            "Turn off two-factor on the site first.",
        ]),
        ("Your phone", [
            "Settings > Export shows QR codes for Google Authenticator: Transfer accounts > Import.",
            "To bring accounts here, scan Google's export with Add.",
        ]),
        ("Keeping keys safe", [
            "Keys stay in this Mac's Keychain. The app has no network access.",
            "Require unlock in Settings hides codes behind Touch ID or your password.",
        ]),
    ]

    private let keys: [(keys: String, action: String)] = [
        ("Control-Option-A", "Open or close from any app"),
        ("Up, Down", "Choose an account"),
        ("Return", "Copy the code"),
        ("Option-Up, Down", "Move the account"),
        ("Command-N", "Add an account"),
        ("Command-V", "Import a copied QR code or link"),
        ("Command-,", "Settings"),
        ("Command-?", "This help"),
        ("Escape", "Go back or close"),
    ]

    var body: some View {
        ScrollView { content }
            .scrollIndicators(.automatic)
            .frame(height: 420)
    }

    var content: some View {
            VStack(alignment: .leading, spacing: Grid.group) {
                ForEach(topics, id: \.title) { topic in
                    VStack(alignment: .leading, spacing: 7) {
                        Text(topic.title).font(.body8)
                        ForEach(topic.lines, id: \.self) { line in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Sprite(rows: PixelArt.heart, pixel: 1)
                                Text(line).font(.small8).foregroundStyle(Color.inkSoft).lineSpacing(5)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                DottedLine()
                VStack(alignment: .leading, spacing: 7) {
                    Text("Shortcuts").font(.body8)
                    ForEach(keys, id: \.keys) { key in
                        HStack(alignment: .firstTextBaseline, spacing: Grid.item) {
                            Text(key.keys).font(.small8).frame(width: 170, alignment: .leading)
                            Text(key.action).font(.small8).foregroundStyle(Color.inkSoft).lineSpacing(5)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .padding(Grid.gutter)
    }
}

struct ExportView: View {
    @State private var page = 0
    private let images: [NSImage]
    private let skipped: [OTPAccount]

    init(accounts: [OTPAccount]) {
        images = Migration.encode(accounts).compactMap(QRCode.make)
        skipped = accounts.filter { !Migration.canExport($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Grid.group) {
            Text("Scan with Google Authenticator: Transfer accounts > Import accounts")
                .font(.small8).fixedSize(horizontal: false, vertical: true)
            if images.indices.contains(page) {
                Image(nsImage: images[page]).interpolation(.none).resizable().scaledToFit()
                    .frame(maxWidth: .infinity).aspectRatio(1, contentMode: .fit).padding(12).pixelBox(.white, unit: 3)
                    .accessibilityLabel("QR code \(page + 1) of \(images.count)")
            }
            if images.count > 1 {
                HStack(spacing: Grid.item) {
                    Button("Previous") { page -= 1 }.disabled(page == 0)
                    Text("\(page + 1) of \(images.count)").monospacedDigit().frame(maxWidth: .infinity)
                    Button("Next") { page += 1 }.disabled(page == images.count - 1)
                }
                .buttonStyle(PixelButtonStyle())
            }
            if !skipped.isEmpty {
                Text("Not exportable: \(skipped.map(\.label).joined(separator: ", "))")
                    .font(.small8).foregroundStyle(Color.inkSoft).lineLimit(3)
            }
        }
        .padding(Grid.gutter)
    }
}
