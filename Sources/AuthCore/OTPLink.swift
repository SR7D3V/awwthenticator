import Foundation

public enum OTPLinkError: LocalizedError, Equatable {
    case notAnOTPLink, missingName, missingSecret, invalidSecret
    case unsupported(String)
    case corruptTransfer

    public var errorDescription: String? {
        switch self {
        case .notAnOTPLink: "Not a two-factor setup code."
        case .missingName: "Missing account name."
        case .missingSecret: "Missing setup key."
        case .invalidSecret: "Invalid setup key."
        case .unsupported(let what): "Not supported: \(what)."
        case .corruptTransfer: "Couldn't read code. Try again."
        }
    }
}

/// One scanned code. Google's "Transfer accounts" export can span several QR codes.
public struct OTPImport: Equatable, Sendable {
    public struct Batch: Equatable, Sendable {
        public var id: Int, index: Int, count: Int
    }
    public var accounts: [OTPAccount]
    public var batch: Batch?
    /// Entries in a transfer that could not be understood.
    public var skipped = 0

    public init(accounts: [OTPAccount], batch: Batch? = nil, skipped: Int = 0) {
        self.accounts = accounts
        self.batch = batch
        self.skipped = skipped
    }
}

public enum OTPLink {
    public static func isOTPLink(_ string: String) -> Bool {
        let s = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return s.hasPrefix("otpauth://") || s.hasPrefix("otpauth-migration://")
    }

    public static func parse(_ string: String) throws -> OTPImport {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parts = URLComponents(string: trimmed) else { throw OTPLinkError.notAnOTPLink }
        switch parts.scheme?.lowercased() {
        case "otpauth": return OTPImport(accounts: [try parseAccount(parts)])
        case "otpauth-migration": return try Migration.decode(parts)
        default: throw OTPLinkError.notAnOTPLink
        }
    }

    private static func parseAccount(_ parts: URLComponents) throws -> OTPAccount {
        guard let type = OTPType(rawValue: parts.host?.lowercased() ?? "") else {
            throw OTPLinkError.unsupported("type \(parts.host ?? "unknown")")
        }
        var query: [String: String] = [:]
        for item in parts.percentEncodedQueryItems ?? [] {
            // Issuers are often form-encoded ("My+Company"), so "+" means space.
            let value = item.value?.replacingOccurrences(of: "+", with: " ").removingPercentEncoding
            if query[item.name.lowercased()] == nil { query[item.name.lowercased()] = value }
        }

        guard let secretText = query["secret"], !secretText.isEmpty else { throw OTPLinkError.missingSecret }
        guard let secret = Base32.decode(secretText), !secret.isEmpty else { throw OTPLinkError.invalidSecret }

        let path = parts.path.hasPrefix("/") ? String(parts.path.dropFirst()) : parts.path
        let (issuer, name) = splitLabel(path, issuer: query["issuer"] ?? "")
        guard !(issuer.isEmpty && name.isEmpty) else { throw OTPLinkError.missingName }

        var account = OTPAccount(issuer: issuer, name: name, secret: secret, type: type)
        if let raw = query["algorithm"], !raw.isEmpty {
            let normalized = raw.uppercased().replacingOccurrences(of: "-", with: "")
                .replacingOccurrences(of: "HMAC", with: "")
            guard let algorithm = OTPAlgorithm(rawValue: normalized) else {
                throw OTPLinkError.unsupported("algorithm \(raw)")
            }
            account.algorithm = algorithm
        }
        if let raw = query["digits"], !raw.isEmpty {
            guard let digits = Int(raw), (6...8).contains(digits) else {
                throw OTPLinkError.unsupported("\(raw) digits")
            }
            account.digits = digits
        }
        if type == .totp, let raw = query["period"], !raw.isEmpty {
            guard let period = Int(raw), (5...3600).contains(period) else {
                throw OTPLinkError.unsupported("period \(raw)")
            }
            account.period = period
        }
        if type == .hotp, let raw = query["counter"], !raw.isEmpty {
            guard let counter = Int64(raw), counter >= 0, counter < .max else {
                throw OTPLinkError.unsupported("counter \(raw)")
            }
            account.counter = counter
        }
        return account
    }

    /// Splits "Issuer:name" and drops the prefix when it only repeats the issuer.
    static func splitLabel(_ label: String, issuer: String) -> (issuer: String, name: String) {
        let label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let issuer = issuer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let colon = label.firstIndex(of: ":") else { return (issuer, label) }
        // Some services form-encode the issuer part ("My+Company"). The account part keeps
        // its "+", which emails such as me+tag@site.com use.
        let prefix = label[..<colon].replacingOccurrences(of: "+", with: " ").trimmingCharacters(in: .whitespaces)
        let rest = label[label.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        if issuer.isEmpty { return (prefix, rest) }
        return prefix.caseInsensitiveCompare(issuer) == .orderedSame ? (issuer, rest) : (issuer, label)
    }
}
