import CryptoKit
import Foundation

public enum OTPType: String, Codable, Sendable { case totp, hotp }

public enum OTPAlgorithm: String, Codable, Sendable, CaseIterable {
    case sha1 = "SHA1", sha256 = "SHA256", sha512 = "SHA512", md5 = "MD5"
}

public struct OTPAccount: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var issuer: String
    public var name: String
    public var secret: Data
    public var type: OTPType
    public var algorithm: OTPAlgorithm
    public var digits: Int
    public var period: Int
    /// The last counter value used. Like Google Authenticator, the counter is
    /// advanced first and the code is generated from the new value.
    public var counter: Int64

    public init(
        id: UUID = UUID(), issuer: String = "", name: String, secret: Data,
        type: OTPType = .totp, algorithm: OTPAlgorithm = .sha1,
        digits: Int = 6, period: Int = 30, counter: Int64 = 0
    ) {
        self.id = id
        self.issuer = issuer
        self.name = name
        self.secret = secret
        self.type = type
        self.algorithm = algorithm
        self.digits = digits
        self.period = period
        self.counter = counter
    }

    /// "Issuer: name", or whichever half exists.
    public var label: String {
        [issuer, name].filter { !$0.isEmpty }.joined(separator: ": ")
    }

    /// Time-based code for a moment in time.
    public func code(at date: Date) -> String {
        code(counter: UInt64(max(0, date.timeIntervalSince1970)) / UInt64(period))
    }

    /// Fraction of the current period still remaining, from 1 down to 0.
    public func remainingFraction(at date: Date) -> Double {
        remainingSeconds(at: date) / Double(period)
    }

    public func remainingSeconds(at date: Date) -> Double {
        let p = Double(period)
        return p - date.timeIntervalSince1970.truncatingRemainder(dividingBy: p)
    }

    /// RFC 4226 code generation.
    public func code(counter: UInt64) -> String {
        let message = withUnsafeBytes(of: counter.bigEndian) { Data($0) }
        let key = SymmetricKey(data: secret)
        let mac: [UInt8]
        switch algorithm {
        case .sha1: mac = Array(HMAC<Insecure.SHA1>.authenticationCode(for: message, using: key))
        case .sha256: mac = Array(HMAC<SHA256>.authenticationCode(for: message, using: key))
        case .sha512: mac = Array(HMAC<SHA512>.authenticationCode(for: message, using: key))
        case .md5: mac = Array(HMAC<Insecure.MD5>.authenticationCode(for: message, using: key))
        }
        // MD5's 16-byte MAC can't hold every 4-bit offset + 4 bytes, so clamp it.
        let offset = min(Int(mac[mac.count - 1] & 0x0f), mac.count - 4)
        let binary = mac[offset..<offset + 4].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) } & 0x7fff_ffff
        let modulus = (0..<digits).reduce(UInt32(1)) { m, _ in m * 10 }
        let digitsString = String(binary % modulus)
        return String(repeating: "0", count: digits - digitsString.count) + digitsString
    }

    /// "123 456" / "1234 5678"
    public static func grouped(_ code: String) -> String {
        let split = code.count == 8 ? 4 : 3
        return "\(code.prefix(split)) \(code.dropFirst(split))"
    }
}
