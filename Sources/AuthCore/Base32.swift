import Foundation

public enum Base32 {
    private static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".utf8)

    /// Lenient decode: ignores case, whitespace, dashes and trailing padding.
    /// Returns nil if any other character is present.
    public static func decode(_ string: String) -> Data? {
        var chars = string.uppercased().unicodeScalars.filter {
            $0 != "-" && !CharacterSet.whitespacesAndNewlines.contains($0)
        }
        while chars.last == "=" { chars.removeLast() }

        var out = Data()
        var buffer: UInt32 = 0
        var bits = 0
        for c in chars {
            guard c.isASCII, let value = alphabet.firstIndex(of: UInt8(c.value)) else { return nil }
            buffer = (buffer << 5) | UInt32(value)
            bits += 5
            if bits >= 8 {
                bits -= 8
                out.append(UInt8(truncatingIfNeeded: buffer >> UInt32(bits)))
                buffer &= (1 << UInt32(bits)) - 1
            }
        }
        return out
    }
}
