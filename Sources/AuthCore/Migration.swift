import Foundation

/// Google Authenticator's "Transfer accounts" format:
/// otpauth-migration://offline?data=<base64 protobuf MigrationPayload>
public enum Migration {
    public static let accountsPerCode = 10

    // MARK: Decode

    static func decode(_ parts: URLComponents) throws -> OTPImport {
        guard let raw = parts.percentEncodedQueryItems?.first(where: { $0.name == "data" })?.value,
              var base64 = raw.removingPercentEncoding else { throw OTPLinkError.corruptTransfer }
        base64 = base64.replacingOccurrences(of: " ", with: "+")
            .replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while base64.hasSuffix("=") { base64.removeLast() }
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        guard let data = Data(base64Encoded: base64) else { throw OTPLinkError.corruptTransfer }

        var result = OTPImport(accounts: [])
        var batch = OTPImport.Batch(id: 0, index: 0, count: 1)
        var reader = ProtoReader(data)
        while let field = try reader.next() {
            switch (field.number, field.value) {
            case (1, .bytes(let bytes)):
                if let account = try decodeAccount(bytes) { result.accounts.append(account) } else { result.skipped += 1 }
            case (3, .varint(let v)): batch.count = Int(Int32(truncatingIfNeeded: v))
            case (4, .varint(let v)): batch.index = Int(Int32(truncatingIfNeeded: v))
            case (5, .varint(let v)): batch.id = Int(Int32(truncatingIfNeeded: v))
            default: break
            }
        }
        guard !result.accounts.isEmpty || result.skipped > 0 else { throw OTPLinkError.corruptTransfer }
        if batch.count > 1 { result.batch = batch }
        return result
    }

    private static func decodeAccount(_ data: Data) throws -> OTPAccount? {
        var secret = Data(), name = "", issuer = ""
        var algorithm: UInt64 = 0, digits: UInt64 = 0, type: UInt64 = 0, counter: UInt64 = 0
        var reader = ProtoReader(data)
        while let field = try reader.next() {
            switch (field.number, field.value) {
            case (1, .bytes(let b)): secret = b
            case (2, .bytes(let b)): name = String(decoding: b, as: UTF8.self)
            case (3, .bytes(let b)): issuer = String(decoding: b, as: UTF8.self)
            case (4, .varint(let v)): algorithm = v
            case (5, .varint(let v)): digits = v
            case (6, .varint(let v)): type = v
            case (7, .varint(let v)): counter = v
            default: break
            }
        }
        let algorithms: [OTPAlgorithm] = [.sha1, .sha1, .sha256, .sha512, .md5]
        guard !secret.isEmpty, algorithm < 5, digits <= 2, type <= 2, counter < UInt64(Int64.max) else { return nil }
        let label = OTPLink.splitLabel(name, issuer: issuer)
        return OTPAccount(
            issuer: label.issuer, name: label.name, secret: secret,
            type: type == 1 ? .hotp : .totp, algorithm: algorithms[Int(algorithm)],
            digits: digits == 2 ? 8 : 6, counter: Int64(counter))
    }

    // MARK: Encode

    /// The format has no field for period and only knows 6 or 8 digits.
    public static func canExport(_ account: OTPAccount) -> Bool {
        (account.type == .hotp || account.period == 30) && (account.digits == 6 || account.digits == 8)
    }

    /// Google Authenticator writes "Issuer:name" here and treats the field as the
    /// account's identity, so bare names that repeat (one email on several sites)
    /// overwrite each other on import. Write it the same way.
    static func exportName(_ account: OTPAccount) -> String {
        let issuer = account.issuer
        guard !issuer.isEmpty, !issuer.contains(":") else { return account.name }
        return "\(issuer):\(account.name)"
    }

    public static func encode(_ accounts: [OTPAccount], batchID: Int32 = .random(in: 1...Int32.max)) -> [String] {
        let exportable = accounts.filter(canExport)
        let chunks = stride(from: 0, to: exportable.count, by: accountsPerCode).map {
            Array(exportable[$0..<min($0 + accountsPerCode, exportable.count)])
        }
        return chunks.enumerated().map { index, chunk in
            var payload = ProtoWriter()
            for account in chunk {
                var entry = ProtoWriter()
                entry.bytes(1, account.secret)
                entry.bytes(2, Data(exportName(account).utf8))
                entry.bytes(3, Data(account.issuer.utf8))
                entry.varint(4, [.sha1: 1, .sha256: 2, .sha512: 3, .md5: 4][account.algorithm]!)
                entry.varint(5, account.digits == 8 ? 2 : 1)
                entry.varint(6, account.type == .hotp ? 1 : 2)
                if account.type == .hotp { entry.varint(7, UInt64(account.counter)) }
                payload.bytes(1, entry.data)
            }
            payload.varint(2, 1)
            payload.varint(3, UInt64(chunks.count))
            payload.varint(4, UInt64(index))
            payload.varint(5, UInt64(batchID))
            let encoded = payload.data.base64EncodedString()
                .addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
            return "otpauth-migration://offline?data=\(encoded)"
        }
    }
}

// MARK: - Minimal protobuf wire format

private struct ProtoReader {
    enum Value { case varint(UInt64), bytes(Data), other }
    private let bytes: [UInt8]
    private var position = 0

    init(_ data: Data) { bytes = Array(data) }

    mutating func next() throws -> (number: UInt64, value: Value)? {
        guard position < bytes.count else { return nil }
        let tag = try varint()
        switch tag & 7 {
        case 0: return (tag >> 3, .varint(try varint()))
        case 1: _ = try take(8); return (tag >> 3, .other)
        case 2: return (tag >> 3, .bytes(try take(try varint())))
        case 5: _ = try take(4); return (tag >> 3, .other)
        default: throw OTPLinkError.corruptTransfer
        }
    }

    private mutating func varint() throws -> UInt64 {
        var result: UInt64 = 0
        for shift in stride(from: UInt64(0), to: 64, by: 7) {
            guard position < bytes.count else { throw OTPLinkError.corruptTransfer }
            let byte = bytes[position]
            position += 1
            result |= UInt64(byte & 0x7f) << shift
            if byte & 0x80 == 0 { return result }
        }
        throw OTPLinkError.corruptTransfer
    }

    private mutating func take(_ count: UInt64) throws -> Data {
        guard count <= UInt64(bytes.count - position) else { throw OTPLinkError.corruptTransfer }
        defer { position += Int(count) }
        return Data(bytes[position..<position + Int(count)])
    }
}

private struct ProtoWriter {
    var data = Data()

    mutating func varint(_ field: UInt64, _ value: UInt64) { raw(field << 3); raw(value) }
    mutating func bytes(_ field: UInt64, _ value: Data) { raw(field << 3 | 2); raw(UInt64(value.count)); data.append(value) }

    private mutating func raw(_ value: UInt64) {
        var v = value
        while v >= 0x80 { data.append(UInt8(v & 0x7f) | 0x80); v >>= 7 }
        data.append(UInt8(v))
    }
}
