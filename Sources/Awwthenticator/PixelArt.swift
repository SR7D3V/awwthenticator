import CoreGraphics

/// Hand-drawn sprites. Shared by the app, the menu bar icon and scripts/icon.
enum PixelArt {
    static let colors: [Character: UInt32] = [
        "K": 0x43264F, // outline
        "W": 0xFFF6E9, // fur
        "S": 0xF3D9D3, // fur shade
        "P": 0xF7A9C0, // pink
        "D": 0xDB5C8A, // deep pink
        "Y": 0xFFD977, // gold
        "O": 0xE9A94B, // gold shade
        "L": 0xFFF1BF, // gold light
        "V": 0x6A4C9C, // violet
        "N": 0x352257, // night
    ]

    enum Mood { case awake, blink, happy, asleep, worried }

    /// The mascot: a padlock with a cat's face. Each row is the left half; the right is mirrored.
    static func cat(_ mood: Mood) -> [String] {
        let eyes: [String] = switch mood {
        case .awake: ["..KWWWWKKWWWWW", "..KWWWWKKWWWWW", "KKKWWWWKKWWWKK", "..KWPPWWWWWWKK"]
        case .blink: ["..KWWWWWWWWWWW", "..KWWWWWWWWWWW", "KKKWWWKKKKWWKK", "..KWPPWWWWWWKK"]
        case .happy: ["..KWWWWKKWWWWW", "..KWWWKWWKWWWW", "KKKWWWKWWKWWKK", "..KWPPWWWWWWKK"]
        case .asleep: ["..KWWWWWWWWWWW", "..KWWWKWWKWWWW", "KKKWWWWKKWWWKK", "..KWPPWWWWWWKK"]
        case .worried: ["..KWWWWWKKWWWW", "..KWWWWKKWWWWW", "KKKWWWWKKWWWKK", "..KWPPWWWWWWKK"]
        }
        let half = [
            "..........KKKK",
            "........KKLLLL",
            ".......KLLYYYY",
            ".......KLYYYYY",
            "...KK..KLYKKKK",
            "...KWK.KLYK...",
            "...KWWKKLYK...",
            "...KWPWKLYK...",
            "...KWPPKLOKKKK",
            "...KWPPWKKWWWW",
            "...KWWWWWWWWWW",
            "..KWWWWWWWWWWW",
        ] + eyes + [
            "KKKWPPWWWWWWWK",
            "..KWWWWWWWWWWK",
            "..KWWWWWWKWWWK",
            "..KWWWWWWWKKKW",
            "..KSWWWWWWWWWW",
            "...KSSSSSSSSSS",
            "....KKKKKKKKKK",
        ]
        return half.map { $0 + String($0.reversed()) }
    }

    /// One-colour version for the menu bar, where the face is cut out.
    static let glyph = [
        "......KKKK......",
        ".....KK..KK.....",
        ".KK..K....K..KK.",
        ".KKK.K....K.KKK.",
        ".KKKKKKKKKKKKKK.",
        ".KKKKKKKKKKKKKK.",
        "KKKKKKKKKKKKKKKK",
        "KKK..KKKKKK..KKK",
        "KKK..KKKKKK..KKK",
        "KKKKKKK..KKKKKKK",
        "KKKKKKK..KKKKKKK",
        "KKKKKK.KK.KKKKKK",
        "KKKKKKKKKKKKKKKK",
        ".KKKKKKKKKKKKKK.",
    ]

    /// The cat that reorders accounts. Below a row it reaches up to push it; above one
    /// (`pressing`) it leans down on it. `dizzy` is after the row bounces back onto it.
    static func pusher(pressing: Bool, dizzy: Bool) -> [String] {
        let face = dizzy
            ? ["..KWWKWWWWWWWWKWWK..", "..KWWWKWWWWWWKWWWK..", "..KWWKWWWKKWWWKWWK..", "..KWWWWWWKKWWWWWWK.."]
            : ["..KWWWKWWWWWWKWWWK..", "..KWWWKWWWWWWKWWWK..", "..KWPPWWWKKWWWPPWK..", "..KWWWWWKWWKWWWWWK.."]
        if pressing {
            return [
                "......K......K......",
                ".....KWK....KWK.....",
                ".....KPWK..KWPK.....",
                "....KWPPWKKWPPWK....",
                "...KWWWWWWWWWWWWK...",
                "..KWWWWWWWWWWWWWWK..",
            ] + face + [
                ".KWKWWWWWWWWWWWWKWK.",
                ".KWKKKKKKKKKKKKKKWK.",
                "KWWWK..........KWWWK",
                "KPPPK..........KPPPK",
                ".KKK............KKK.",
            ]
        }
        return [
            ".KKK............KKK.",
            "KPPPK..........KPPPK",
            "KWWWK..........KWWWK",
            ".KWK..K......K..KWK.",
            ".KWK.KWK....KWK.KWK.",
            ".KWK.KPWK..KWPK.KWK.",
            ".KWKKWPPWKKWPPWKKWK.",
            ".KWWWWWWWWWWWWWWWWK.",
            "..KWWWWWWWWWWWWWWK..",
        ] + face + [
            "...KWWWWWWWWWWWWK...",
            "....KKKKKKKKKKKK....",
        ]
    }

    static let heart = [".KK.KK.", "KPWKPPK", "KPPPPPK", "KPPPPDK", ".KPPDK.", "..KDK..", "...K..."]
    static let star = ["...K...", "..KYK..", "KKKYKKK", "KYYYYYK", ".KYYYK.", "KYYKYYK", "KKK.KKK"]
    static let gear = ["..K.K..", ".KKKKK.", "KKK.KKK", ".K...K.", "KKK.KKK", ".KKKKK.", "..K.K.."]
    static let close = ["K.....K", ".K...K.", "..K.K..", "...K...", "..K.K..", ".K...K.", "K.....K"]
    static let back = ["...K...", "..KK...", ".KKKKKK", "KKKKKKK", ".KKKKKK", "..KK...", "...K..."]
    static let plus = ["..KK..", "..KK..", "KKKKKK", "KKKKKK", "..KK..", "..KK.."]
    static let pencil = [".....KK", "....K.K", "...K.K.", "..K.K..", ".K.K...", "KKK....", "KK....."]
    static let arrowUp = ["...K...", "..KKK..", ".KKKKK.", "KKKKKKK"]
    static let arrowDown = ["KKKKKKK", ".KKKKK.", "..KKK..", "...K..."]
    static let cursor = ["K...", "KK..", "KKK.", "KKKK", "KKK.", "KK..", "K..."]
    static let search = [".KKK...", "K...K..", "K...K..", "K...K..", ".KKKK..", "....KK.", ".....KK"]
    static let reload = [".KKKK.K", "K....KK", "K...KKK", "K......", "K.....K", "K....K.", ".KKKK.."]
    static let camera = ["..KKKK...", "KKKKKKKKK", "K.......K", "K..KKK..K", "K.K...K.K", "K.K...K.K", "K..KKK..K", "KKKKKKKKK"]
    static let screen = ["KKKKKKKKK", "K.......K", "K.K.KK..K", "K.KK.K..K", "K.......K", "KKKKKKKKK", "...KKK...", "..KKKKK.."]
    static let picture = ["KKKKKKKKK", "K.....K.K", "K..K....K", "K.KKK.K.K", "KKKKKKKKK", "KKKKKKKKK", "KKKKKKKKK"]
    static let key = [".KKK......", "K...K.....", "K...KKKKKK", "K...K..K.K", ".KKK...K.K"]

    static func draw(_ rows: [String], in context: CGContext, at origin: CGPoint, pixel: CGFloat, height: CGFloat) {
        for (y, row) in rows.enumerated() {
            for (x, c) in row.enumerated() {
                guard let hex = colors[c] else { continue }
                fill(context, hex, CGRect(x: origin.x + CGFloat(x) * pixel, y: height - origin.y - CGFloat(y + 1) * pixel, width: pixel, height: pixel))
            }
        }
    }

    static func fill(_ context: CGContext, _ hex: UInt32, _ rect: CGRect) {
        context.setFillColor(CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1))
        context.fill(rect)
    }
}
