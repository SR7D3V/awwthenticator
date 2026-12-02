import AuthCore
import SwiftUI

struct ListView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: AccountStore
    @FocusState private var searching: Bool

    /// Follows the number of accounts, not matches, so the window is still while you search.
    private var listHeight: CGFloat {
        let count = CGFloat(store.accounts.count)
        return count > 6 ? 5 * Grid.row + 30 : count * Grid.row
    }

    var body: some View {
        let matches = model.matches
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: Grid.item) {
                HStack(spacing: 8) {
                    Sprite(rows: PixelArt.search, tint: .inkSoft)
                    PromptField(title: "Search", prompt: "Search", text: $model.search).focused($searching)
                }
                .padding(.horizontal, 12).frame(height: Grid.control).pixelBox(.white)
                Button { model.screen = .add } label: {
                    HStack(spacing: 7) { Sprite(rows: PixelArt.plus, tint: .ink); Text("Add") }
                }
                .buttonStyle(PixelButtonStyle(kind: .primary)).help("Add account (⌘N)")
            }
            .padding(.horizontal, Grid.gutter).padding(.top, Grid.gutter).padding(.bottom, Grid.item - 3)

            if matches.isEmpty {
                VStack(spacing: Grid.item) {
                    Text("No results")
                    Button("Clear search") { model.search = "" }.buttonStyle(PixelButtonStyle())
                }
                .frame(maxWidth: .infinity).frame(height: max(listHeight, 120))
            } else {
                ScrollViewReader { scroller in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(matches) { AccountRow(account: $0).id($0.id) }
                        }
                    }
                    .scrollIndicators(.never) // a cut-off row shows there is more
                    .frame(height: listHeight)
                    .onChange(of: model.selection) { _, id in if let id { scroller.scrollTo(id) } }
                }
            }
        }
        .onAppear { searching = true }
        .onChange(of: model.dialog == nil) { _, closed in if closed { searching = true } }
    }
}

struct AccountRow: View {
    let account: OTPAccount
    @EnvironmentObject private var model: AppModel
    @State private var hovering = false

    private var isSelected: Bool { model.selection == account.id }

    var body: some View {
        Group {
            if account.type == .totp {
                // Aligned to whole seconds so codes change exactly when they should.
                TimelineView(.periodic(from: Date(timeIntervalSince1970: Date.now.timeIntervalSince1970.rounded(.down)), by: 1)) { context in
                    let left = Int(account.remainingSeconds(at: context.date).rounded(.up))
                    row(code: account.code(at: context.date), expiring: left <= 5) {
                        EnergyBar(fraction: account.remainingFraction(at: context.date), seconds: left)
                    }
                }
            } else {
                let code = model.counterCodes[account.id]
                row(code: code, expiring: false) {
                    Button { model.selection = account.id; model.generate(account) } label: {
                        HStack(spacing: 6) { Sprite(rows: PixelArt.reload, tint: .ink); Text(code == nil ? "Get code" : "New").font(.small8) }
                            .padding(.horizontal, 10).frame(height: 28).pixelBox(.cream)
                    }
                    .buttonStyle(.plain).disabled(model.coolingDown.contains(account.id))
                    .opacity(model.coolingDown.contains(account.id) ? 0.45 : 1)
                }
            }
        }
        .background(isSelected ? Color.blush : hovering ? Color.blush.opacity(0.5) : .clear)
        .overlay(alignment: .top) { DottedLine().padding(.horizontal, Grid.gutter) }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { model.use(account) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.use(account) }
        .accessibilityAction(named: "Edit") { model.screen = .edit(account.id) }
    }

    private func row(code: String?, expiring: Bool, @ViewBuilder trailing: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(account.label).font(.body8).lineLimit(1).truncationMode(.middle).help(account.label)
                Spacer(minLength: 0)
                Button { model.screen = .edit(account.id) } label: {
                    Sprite(rows: PixelArt.pencil, tint: .inkSoft).frame(width: 28, height: 20, alignment: .trailing).contentShape(Rectangle())
                }
                .buttonStyle(.plain).opacity(hovering || isSelected ? 1 : 0).help("Edit").accessibilityHidden(true)
            }
            .frame(height: 20)
            HStack(spacing: 8) {
                Text(model.copied == account.id ? "Copied" : code.map(OTPAccount.grouped) ?? "--- ---")
                    .font(.code8).monospacedDigit()
                    .foregroundStyle(expiring || model.copied == account.id ? Color.rose : code == nil ? .inkSoft : .violet)
                    .accessibilityLabel(code.map { $0.map(String.init).joined(separator: " ") } ?? "No code")
                Spacer(minLength: 0)
                trailing()
            }
            .frame(height: 28)
        }
        .padding(.horizontal, Grid.gutter)
        .frame(height: Grid.row)
        // The cursor sits in the margin, so text lines up with the search box.
        .overlay(alignment: .leading) { Sprite(rows: PixelArt.cursor, tint: .rose).padding(.leading, 4).opacity(isSelected ? 1 : 0) }
    }
}

/// Time left, as a game energy bar.
struct EnergyBar: View {
    let fraction: Double
    let seconds: Int

    var body: some View {
        let filled = Int((fraction * 8).rounded(.up)), low = seconds <= 5
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                ForEach(0..<8, id: \.self) { i in
                    Rectangle().fill(i < filled ? (low ? Color.rose : .pink) : Color.lilac.opacity(0.5)).frame(width: 6, height: 10)
                }
            }
            .padding(4).pixelBox(.cream)
            Text("\(seconds)").font(.small8).monospacedDigit().foregroundStyle(low ? Color.rose : .inkSoft)
                .fixedSize().frame(width: 22, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("\(seconds) seconds left")
    }
}

struct DottedLine: View {
    var body: some View {
        Canvas { context, size in
            for x in stride(from: CGFloat(0), to: size.width, by: 6) {
                context.fill(Path(CGRect(x: x, y: 0, width: 2, height: 2)), with: .color(.pink))
            }
        }
        .frame(height: 2).accessibilityHidden(true)
    }
}
