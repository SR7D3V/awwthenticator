import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
    static let ink = Color(hex: 0x43264F)
    static let inkSoft = Color(hex: 0x7A5A80)
    static let cream = Color(hex: 0xFFF6E9)
    static let blush = Color(hex: 0xFCDDE0)
    static let pink = Color(hex: 0xF7A9C0)
    static let rose = Color(hex: 0xB8336A)
    static let lilac = Color(hex: 0xD9C7F2)
    static let violet = Color(hex: 0x6A4C9C)
    static let gold = Color(hex: 0xFFD977)
}

extension Font {
    /// Press Start 2P is drawn on an 8-pixel grid, so multiples of 4 stay crisp on Retina.
    private static func pixel(_ size: CGFloat) -> Font { .custom("PressStart2P-Regular", fixedSize: size) }
    static let small8 = pixel(10), body8 = pixel(12), title8 = pixel(16), code8 = pixel(24)
}

/// One set of measurements for every screen.
enum Grid {
    /// Space between the cream area's edge and its content.
    static let gutter: CGFloat = 16
    /// Cream area's distance from the window edge, including its outline.
    static let frame: CGFloat = 12
    /// Lines the title bar and footer up with the content.
    static let edge = frame + gutter
    /// Between items in a group, and between groups.
    static let item: CGFloat = 12, group: CGFloat = 16
    static let control: CGFloat = 36
    static let row: CGFloat = 72
}

/// A rectangle with stair-step corners, like an 8-bit window.
struct PixelRect: InsettableShape {
    var unit: CGFloat = 2
    var steps = 2
    var inset: CGFloat = 0

    func inset(by amount: CGFloat) -> PixelRect { var s = self; s.inset += amount; return s }

    func path(in full: CGRect) -> Path {
        let r = full.insetBy(dx: inset, dy: inset)
        // Offsets walking one corner from the side to the top.
        var corner: [(CGFloat, CGFloat)] = []
        for i in 0..<steps {
            corner.append((CGFloat(i) * unit, CGFloat(steps - i) * unit))
            corner.append((CGFloat(i + 1) * unit, CGFloat(steps - i) * unit))
        }
        corner.append((CGFloat(steps) * unit, 0))
        var points = corner.map { CGPoint(x: r.minX + $0.0, y: r.minY + $0.1) }
        points += corner.reversed().map { CGPoint(x: r.maxX - $0.0, y: r.minY + $0.1) }
        points += corner.map { CGPoint(x: r.maxX - $0.0, y: r.maxY - $0.1) }
        points += corner.reversed().map { CGPoint(x: r.minX + $0.0, y: r.maxY - $0.1) }
        return Path { $0.addLines(points); $0.closeSubpath() }
    }
}

extension View {
    /// Filled box with a hard outline.
    func pixelBox(_ fill: Color, border: Color = .ink, unit: CGFloat = 2) -> some View {
        background {
            ZStack {
                PixelRect(unit: unit).fill(border)
                PixelRect(unit: unit, steps: 1).inset(by: unit).fill(fill)
            }
        }
    }
}

struct Sprite: View {
    let rows: [String]
    var pixel: CGFloat = 2
    /// Recolours a one-colour sprite.
    var tint: Color?

    var body: some View {
        Canvas { context, _ in
            for (y, row) in rows.enumerated() {
                for (x, c) in row.enumerated() where c != "." {
                    let color = tint ?? Color(hex: PixelArt.colors[c] ?? 0)
                    context.fill(Path(CGRect(x: CGFloat(x) * pixel, y: CGFloat(y) * pixel, width: pixel, height: pixel)), with: .color(color),
                                 style: FillStyle(antialiased: false))
                }
            }
        }
        .frame(width: CGFloat(rows.map(\.count).max() ?? 0) * pixel, height: CGFloat(rows.count) * pixel)
        .accessibilityHidden(true)
    }
}

struct PixelButtonStyle: ButtonStyle {
    enum Kind { case primary, plain, danger }
    var kind = Kind.plain
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed
        let fill: Color = if !isEnabled { .blush } else { switch kind {
        case .primary: hovering ? Color(hex: 0xFFBDD0) : .pink
        case .plain: hovering ? .blush : .cream
        case .danger: hovering ? Color(hex: 0xA02A5A) : .rose
        } }
        configuration.label
            .font(.body8)
            .foregroundStyle(!isEnabled ? Color.inkSoft : kind == .danger ? .cream : .ink)
            .padding(.horizontal, 14).frame(minHeight: Grid.control)
            .pixelBox(fill, border: isEnabled ? .ink : .inkSoft)
            .offset(y: down ? 3 : 0)
            .background(PixelRect().fill(Color.ink).offset(y: 3).opacity(isEnabled ? 1 : 0))
            .padding(.bottom, 3)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}

/// Small square icon button for the title bar.
struct IconButton: View {
    let icon: [String]
    let label: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Sprite(rows: icon, tint: .ink).frame(width: 28, height: 28).pixelBox(hovering ? .gold : .cream).contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hovering = $0 }.help(label).accessibilityLabel(label)
    }
}

struct PixelToggle: View {
    let title: String
    var detail: String?
    let isOn: Bool
    let set: (Bool) -> Void

    var body: some View {
        Button { set(!isOn) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 7) {
                    Text(title).font(.body8)
                    if let detail { Text(detail).font(.small8).foregroundStyle(Color.inkSoft).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer(minLength: 0)
                ZStack(alignment: isOn ? .trailing : .leading) {
                    Color.clear.frame(width: 48, height: 24).pixelBox(isOn ? .pink : .lilac)
                    Color.clear.frame(width: 22, height: 24).pixelBox(.cream)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityHint(detail ?? "")
        .accessibilityValue(isOn ? "On" : "Off").accessibilityAddTraits(.isToggle)
        .accessibilityAction { set(!isOn) }
    }
}

/// A row of options where exactly one is picked.
struct PixelChoice<Value: Hashable>: View {
    let title: String
    let options: [(String, Value)]
    @Binding var selection: Value

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.small8).foregroundStyle(Color.inkSoft)
            HStack(spacing: 6) {
                ForEach(options, id: \.1) { name, value in
                    Button { selection = value } label: {
                        Text(name).font(.small8).lineLimit(1)
                            .frame(maxWidth: .infinity, minHeight: 28)
                            .pixelBox(selection == value ? .pink : .cream).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(selection == value ? .isSelected : [])
                }
            }
        }
        .accessibilityElement(children: .contain).accessibilityLabel(title)
    }
}

/// A text field whose prompt is dark enough to read on white.
struct PromptField: View {
    let title: String
    let prompt: String
    @Binding var text: String

    var body: some View {
        TextField(title, text: $text, prompt: Text(""))
            .textFieldStyle(.plain).labelsHidden().font(.body8).autocorrectionDisabled()
            .background(alignment: .leading) {
                if text.isEmpty {
                    Text(prompt).font(.body8).foregroundStyle(Color.inkSoft).lineLimit(1)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
    }
}

struct PixelField: View {
    let title: String
    let prompt: String
    @Binding var text: String
    var disabled = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.small8).foregroundStyle(Color.inkSoft)
            PromptField(title: title, prompt: prompt, text: $text)
                .padding(.horizontal, 12).frame(height: Grid.control).pixelBox(.white)
                .disabled(disabled).opacity(disabled ? 0.5 : 1)
        }
    }
}
