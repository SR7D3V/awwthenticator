import AuthCore
import SwiftUI

struct ListView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: AccountStore
    @FocusState private var searching: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Follows the number of accounts, not matches, so the window is still while you search.
    private var listHeight: CGFloat {
        let count = CGFloat(store.accounts.count)
        if model.isArranging { return count > 10 ? 10 * AccountRow.tileHeight + 20 : count * AccountRow.tileHeight }
        return count > 6 ? 5 * Grid.row + 30 : count * Grid.row
    }

    // The tile being dragged while arranging.
    @State private var dragID: UUID?
    @State private var dragFrom = 0
    @State private var dragTo = 0
    @State private var dragY: CGFloat = 0
    private var pitch: CGFloat { AccountRow.tileHeight }
    private var settle: Animation? { reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.82) }

    var body: some View {
        let matches = model.matches
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: Grid.item) {
                HStack(spacing: 8) {
                    Sprite(rows: PixelArt.search, tint: .inkSoft)
                    PromptField(title: "Search", prompt: "Search", text: $model.search).focused($searching)
                }
                .padding(.horizontal, 12).frame(height: Grid.control).pixelBox(.white)
                Button { model.isArranging.toggle() } label: {
                    HStack(spacing: 7) {
                        Sprite(rows: PixelArt.pencil, tint: .ink)
                        Text(model.isArranging ? "Done" : "Edit")
                    }
                }
                .buttonStyle(PixelButtonStyle(kind: model.isArranging ? .primary : .plain))
                .help(model.isArranging ? "Finish arranging" : "Reorder or rename accounts")
                .disabled(store.accounts.isEmpty)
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
                // Numbers count the whole list, so they stay put while searching.
                let positions = Dictionary(uniqueKeysWithValues: store.accounts.enumerated().map { ($1.id, $0 + 1) })
                ScrollViewReader { scroller in
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(Array(matches.enumerated()), id: \.element.id) { index, account in
                                AccountRow(account: account, position: dragID == nil ? positions[account.id] ?? 0 : slot(at: index, of: account.id) + 1,
                                           isDragging: dragID == account.id)
                                    .id(account.id)
                                    .offset(y: offset(at: index, of: account.id, count: matches.count))
                                    // Above the rest while dragged; the cat reaches over the next row.
                                    .zIndex(dragID == account.id ? 2 : model.push?.id == account.id ? 1 : 0)
                                    .gesture(drag(account.id, at: index, count: matches.count), including: model.isArranging ? .all : .subviews)
                            }
                        }
                        .coordinateSpace(name: Self.space)
                    }
                    .scrollIndicators(.never) // a cut-off row shows there is more
                    .frame(height: listHeight)
                    .onChange(of: model.selection) { _, id in if let id { scroller.scrollTo(id) } }
                    // Keep the block being moved, and the cat behind it, in view.
                    .onChange(of: model.push?.token) { _, token in
                        guard token != nil, let id = model.push?.id else { return }
                        // Centred, so there is a row's room for the cat on either side.
                        withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.9)) {
                            scroller.scrollTo(id, anchor: .center)
                        }
                    }
                }
            }
        }
        .onAppear { searching = true }
        .onChange(of: model.dialog == nil) { _, closed in if closed { searching = true } }
        .onChange(of: model.isArranging) { dragID = nil }
    }

    private static let space = "arrange"

    /// The dragged tile follows the pointer. The tiles it passes, once it's more than halfway
    /// over them, slide over to fill the gap it left.
    private func offset(at index: Int, of id: UUID, count: Int) -> CGFloat {
        guard let dragID else { return 0 }
        if id == dragID {
            // Past either end it stretches, as if held back.
            let top = -CGFloat(dragFrom) * pitch, bottom = CGFloat(count - 1 - dragFrom) * pitch
            if dragY < top { return top + (dragY - top) * 0.3 }
            if dragY > bottom { return bottom + (dragY - bottom) * 0.3 }
            return dragY
        }
        if dragFrom < dragTo, index > dragFrom, index <= dragTo { return -pitch }
        if dragFrom > dragTo, index >= dragTo, index < dragFrom { return pitch }
        return 0
    }

    /// Where a tile would land if the drag ended now, so the numbers update as tiles move.
    private func slot(at index: Int, of id: UUID) -> Int {
        if id == dragID { return dragTo }
        if dragFrom < dragTo, index > dragFrom, index <= dragTo { return index - 1 }
        if dragFrom > dragTo, index >= dragTo, index < dragFrom { return index + 1 }
        return index
    }

    private func drag(_ id: UUID, at index: Int, count: Int) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.space))
            .onChanged { value in
                if dragID == nil {
                    guard model.search.isEmpty else { return }
                    dragID = id; dragFrom = index; dragTo = index
                    model.selection = id
                }
                guard dragID == id else { return }
                NSCursor.closedHand.set()
                dragY = value.translation.height
                let target = min(max(dragFrom + Int((dragY / pitch).rounded()), 0), count - 1)
                if target != dragTo { withAnimation(settle) { dragTo = target } }
            }
            .onEnded { _ in
                guard dragID == id else { return }
                let from = dragFrom, to = dragTo
                // Let go past the top or bottom: it springs back, and the cat bumps its head.
                let beyond = dragY < -CGFloat(from) * pitch - pitch * 0.35 ? -1
                    : dragY > CGFloat(count - 1 - from) * pitch + pitch * 0.35 ? 1 : 0
                withAnimation(settle) {
                    model.move(id, to: to)
                    dragID = nil
                    dragY = 0
                }
                NSCursor.openHand.set()
                if to == from, beyond != 0 { model.reorder(id, by: beyond) }
            }
    }
}

struct AccountRow: View {
    let account: OTPAccount
    /// Place in the whole list, from 1.
    let position: Int
    var isDragging = false
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    private var isSelected: Bool { model.selection == account.id }
    /// Set while this row is being reordered.
    private var push: AppModel.Push? { model.push?.id == account.id ? model.push : nil }

    var body: some View {
        KeyframeAnimator(initialValue: Bump(), trigger: reduceMotion ? 0 : push?.token ?? 0) { bump in
            let lifted = push != nil || isDragging
            let catAbove = (push?.step ?? -1) > 0
            content
                .background(lifted ? .clear : isSelected ? Color.blush : hovering ? Color.blush.opacity(0.5) : .clear)
                .background { if lifted { LiftedBlock() } }
                .offset(y: bump.block)
                .overlay(alignment: .top) { DottedLine().padding(.horizontal, Grid.gutter).opacity(lifted ? 0 : 1) }
                .overlay(alignment: catAbove ? .top : .bottom) {
                    if let push, !reduceMotion {
                        PushingCat(fromAbove: push.step > 0, bump: bump)
                            .allowsHitTesting(false) // clicks go to the row underneath
                            .transition(.scale(scale: 0.4, anchor: catAbove ? .top : .bottom).combined(with: .opacity))
                    }
                }
        } keyframes: { _ in
            bumpKeyframes
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onContinuousHover { phase in
            guard model.isArranging, !isDragging else { return }
            if case .active = phase { NSCursor.openHand.set() } else { NSCursor.arrow.set() }
        }
        .onTapGesture { if model.isArranging { model.screen = .edit(account.id) } else { model.use(account) } }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.use(account) }
        .accessibilityAction(named: "Edit") { model.screen = .edit(account.id) }
        .accessibilityAction(named: "Move up") { move(by: -1) }
        .accessibilityAction(named: "Move down") { move(by: 1) }
    }

    private func move(by step: Int) {
        model.selection = account.id
        model.reorder(account.id, by: step)
    }

    /// A push only squashes the cat. At either end the block bumps the wall and bounces back onto its head.
    @KeyframesBuilder<Bump> private var bumpKeyframes: some Keyframes<Bump> {
        let pushed: CGFloat = push == nil ? 0 : 1
        let wall: CGFloat = push?.blocked == true ? 1 : 0
        let moved = pushed - wall
        let toward = CGFloat(push?.step ?? 0) // toward the wall, in screen points
        KeyframeTrack(\.block) {
            CubicKeyframe(6 * toward * wall, duration: 0.07)
            CubicKeyframe(-5 * toward * wall, duration: 0.08)
            SpringKeyframe(0, duration: 0.4, spring: .bouncy)
        }
        KeyframeTrack(\.cat) {
            CubicKeyframe(-2 * moved - 6 * wall, duration: 0.07)
            CubicKeyframe(9 * wall, duration: 0.08)
            CubicKeyframe(9 * wall, duration: 0.35)
            SpringKeyframe(0, duration: 0.3)
        }
        KeyframeTrack(\.squash) {
            CubicKeyframe(1 - 0.22 * moved + 0.12 * wall, duration: 0.07)
            CubicKeyframe(1 + 0.1 * moved - 0.38 * wall, duration: 0.08)
            CubicKeyframe(1 - 0.25 * wall, duration: 0.3)
            SpringKeyframe(1, duration: 0.35, spring: .bouncy)
        }
        KeyframeTrack(\.dizzy) {
            LinearKeyframe(0, duration: 0.15)
            LinearKeyframe(wall, duration: 0.01)
            LinearKeyframe(wall, duration: 0.65)
            LinearKeyframe(0, duration: 0.01)
        }
        KeyframeTrack(\.spin) {
            LinearKeyframe(0, duration: 0.15)
            LinearKeyframe(1.6 * wall, duration: 0.67)
        }
    }

    private var content: some View {
        Group {
            if model.isArranging {
                tile
            } else if account.type == .totp {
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
    }

    private func row(code: String?, expiring: Bool, @ViewBuilder trailing: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                MarqueeText(text: account.label).help(account.label)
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
        .padding(.leading, Self.textInset).padding(.trailing, Grid.gutter)
        .frame(height: Grid.row)
        .overlay(alignment: .leading) { numberColumn }
    }

    /// While arranging: a short tile with just the name, and a grip to drag it by.
    private var tile: some View {
        HStack(spacing: Grid.item) {
            MarqueeText(text: account.label).help(account.label)
            Sprite(rows: PixelArt.grip, tint: .inkSoft)
        }
        .padding(.leading, Self.textInset).padding(.trailing, Grid.gutter + 4)
        .frame(height: Self.tileHeight)
        .overlay(alignment: .leading) { numberColumn }
    }

    /// The cursor sits in the margin, then the number, then the text.
    private var numberColumn: some View {
        HStack(spacing: 0) {
            // The lifted block already shows which row it is.
            Sprite(rows: PixelArt.cursor, tint: .rose).opacity(isSelected && push == nil && !isDragging ? 1 : 0)
            Text("\(position)").font(.body8).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(isSelected ? Color.rose : .inkSoft)
                .frame(width: Self.textInset - 24, alignment: .center)
                .accessibilityLabel("Number \(position)")
        }
        .padding(.leading, 4)
    }

    /// Margin for the cursor, a column for numbers up to 99, and a gap before the text.
    static let textInset: CGFloat = 56
    /// Row height while arranging.
    static let tileHeight: CGFloat = 48
}

/// How a row and its cat move during one push. Distances are in points.
struct Bump {
    /// The row, toward the wall when positive in the push direction.
    var block: CGFloat = 0
    /// The cat, away from the row when positive.
    var cat: CGFloat = 0
    /// The cat's height, squashed below 1.
    var squash: CGFloat = 1
    var dizzy: CGFloat = 0
    /// Turns of the stars around the cat's head.
    var spin: CGFloat = 0
}

/// The row being moved, drawn as a block lifted off the list.
struct LiftedBlock: View {
    var body: some View {
        ZStack {
            PixelRect(unit: 2).fill(Color.ink.opacity(0.2)).offset(x: 3, y: 3)
            Color.clear.pixelBox(.blush)
        }
        .padding(.horizontal, 6).padding(.vertical, 2)
    }
}

/// The cat that pushes a row up from below, or presses it down from above.
struct PushingCat: View {
    let fromAbove: Bool
    let bump: Bump
    static let height: CGFloat = 30

    var body: some View {
        let turn = Double(bump.spin) * 2 * .pi
        // Squash toward the block, from the cat's far side.
        let base: UnitPoint = fromAbove ? .top : .bottom
        ZStack {
            Sprite(rows: PixelArt.pusher(pressing: fromAbove, dizzy: bump.dizzy > 0.5))
                .scaleEffect(x: 1 + (1 - bump.squash) * 0.5, y: bump.squash, anchor: base)
            // Stars circle its head.
            ForEach(0..<2) { i in
                let angle = turn + Double(i) * .pi
                Sprite(rows: PixelArt.star)
                    .offset(x: cos(angle) * 26, y: (fromAbove ? -6 : 7) + sin(angle) * 4)
                    .opacity(Double(bump.dizzy))
            }
        }
        .frame(height: Self.height)
        // Paws against the block's edge, pushed back by `bump.cat`.
        .offset(y: (fromAbove ? -1 : 1) * (Self.height + bump.cat))
    }
}

/// One line of text. If it doesn't fit, it scrolls round and round, pausing at the start of each loop.
struct MarqueeText: View {
    let text: String
    var font: Font = .body8
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var textWidth: CGFloat = 0
    @State private var boxWidth: CGFloat = 0
    @State private var start = Date.now

    private let gap: CGFloat = 48
    /// Points a second: slow enough to read.
    private let speed: CGFloat = 32
    private let pause: TimeInterval = 1.5

    var body: some View {
        let scrolls = !reduceMotion && boxWidth > 0 && textWidth > boxWidth + 0.5
        // Sizes the line, and shows it when it fits or when motion is reduced.
        Text(text).font(font).lineLimit(1).truncationMode(.middle)
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(scrolls ? 0 : 1)
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { boxWidth = $0 }
            .background {
                Text(text).font(font).fixedSize().hidden()
                    .onGeometryChange(for: CGFloat.self, of: \.size.width) { textWidth = $0 }
            }
            .overlay(alignment: .leading) {
                if scrolls {
                    TimelineView(.animation) { context in
                        let loop = textWidth + gap
                        let t = context.date.timeIntervalSince(start).truncatingRemainder(dividingBy: Double(loop / speed) + pause)
                        HStack(spacing: gap) { Text(text); Text(text) }
                            .font(font).fixedSize()
                            .offset(x: -(CGFloat(max(0, t - pause)) * speed).rounded())
                    }
                    .frame(width: boxWidth, alignment: .leading).clipped()
                }
            }
            .onChange(of: text) { start = .now }
            .accessibilityElement(children: .ignore).accessibilityLabel(text)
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
