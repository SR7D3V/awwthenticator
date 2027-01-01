import XCTest
@testable import AuthCore

final class AuthCoreTests: XCTestCase {
    let rfcSecret = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ" // "12345678901234567890"

    func testBase32() {
        XCTAssertEqual(Base32.decode(rfcSecret), Data("12345678901234567890".utf8))
        XCTAssertEqual(Base32.decode(" gezd-gnbv gy3t qojq==\n"), Data("1234567890".utf8))
        XCTAssertNil(Base32.decode("GEZD1"))
        XCTAssertNil(Base32.decode("GEZDé"))
    }

    func testRFC4226Vectors() {
        let a = OTPAccount(name: "x", secret: Base32.decode(rfcSecret)!, type: .hotp)
        let expected = ["755224", "287082", "359152", "969429", "338314", "254676", "287922", "162583", "399871", "520489"]
        XCTAssertEqual((0..<10).map { a.code(counter: $0) }, expected)
    }

    func testRFC6238Vectors() {
        let seed = { (n: Int) in Data(String(repeating: "1234567890", count: 7).prefix(n).utf8) }
        let cases: [(TimeInterval, String, String, String)] = [
            (59, "94287082", "46119246", "90693936"),
            (1111111109, "07081804", "68084774", "25091201"),
            (1111111111, "14050471", "67062674", "99943326"),
            (1234567890, "89005924", "91819424", "93441116"),
            (2000000000, "69279037", "90698825", "38618901"),
            (20000000000, "65353130", "77737706", "47863826"),
        ]
        for (t, s1, s256, s512) in cases {
            let date = Date(timeIntervalSince1970: t)
            XCTAssertEqual(OTPAccount(name: "", secret: seed(20), algorithm: .sha1, digits: 8).code(at: date), s1)
            XCTAssertEqual(OTPAccount(name: "", secret: seed(32), algorithm: .sha256, digits: 8).code(at: date), s256)
            XCTAssertEqual(OTPAccount(name: "", secret: seed(64), algorithm: .sha512, digits: 8).code(at: date), s512)
        }
    }

    func testMD5NeverReadsOutOfBounds() {
        let a = OTPAccount(name: "", secret: Data([1, 2, 3]), algorithm: .md5)
        for c in 0..<500 { XCTAssertEqual(a.code(counter: UInt64(c)).count, 6) }
    }

    func testLinkParsing() throws {
        let a = try OTPLink.parse("otpauth://totp/Example%20Co:me%40site.com?secret=\(rfcSecret)&issuer=Example+Co&algorithm=SHA256&digits=8&period=60").accounts[0]
        XCTAssertEqual([a.issuer, a.name], ["Example Co", "me@site.com"])
        XCTAssertEqual(a.algorithm, .sha256)
        XCTAssertEqual([a.digits, a.period], [8, 60])

        let b = try OTPLink.parse("otpauth://hotp/GitHub:bob?secret=\(rfcSecret)&counter=7").accounts[0]
        XCTAssertEqual([b.issuer, b.name], ["GitHub", "bob"])
        XCTAssertEqual(b.counter, 7)
    }

    /// Some services form-encode the label, so "+" in the issuer part means a space.
    /// A "+" in the account name is left alone: emails like me+tag@site.com use it.
    func testPlusInLabel() throws {
        func parse(_ link: String) throws -> [String] {
            let a = try OTPLink.parse(link).accounts[0]
            return [a.issuer, a.name]
        }
        let s = rfcSecret
        XCTAssertEqual(try parse("otpauth://totp/Big+School+of+Things:me+tag@x.edu?secret=\(s)&issuer=Big%20School%20of%20Things"),
                       ["Big School of Things", "me+tag@x.edu"])
        XCTAssertEqual(try parse("otpauth://totp/Big+School:me@x.edu?secret=\(s)&issuer=Big+School"), ["Big School", "me@x.edu"])
        XCTAssertEqual(try parse("otpauth://totp/My+Company:me+tag@x.com?secret=\(s)"), ["My Company", "me+tag@x.com"])
        XCTAssertEqual(try parse("otpauth://totp/me+tag@x.com?secret=\(s)"), ["", "me+tag@x.com"])
        XCTAssertEqual(try parse("otpauth://totp/Other:me@x.com?secret=\(s)&issuer=Big+School"), ["Big School", "Other:me@x.com"])
    }

    func testBadLinks() {
        let s = rfcSecret
        for (link, error) in [
            ("https://example.com", OTPLinkError.notAnOTPLink),
            ("otpauth://totp/a", .missingSecret),
            ("otpauth://totp/a?secret=0189", .invalidSecret),
            ("otpauth://totp/?secret=\(s)", .missingName),
            ("otpauth://totp/a?secret=\(s)&period=0", .unsupported("period 0")),
            ("otpauth://totp/a?secret=\(s)&digits=99", .unsupported("99 digits")),
            ("otpauth-migration://offline?data=CgU", .corruptTransfer),
        ] {
            XCTAssertThrowsError(try OTPLink.parse(link), link) { XCTAssertEqual($0 as? OTPLinkError, error, link) }
        }
    }

    /// Payload built by a separate Python encoder from the published schema,
    /// including an unknown algorithm and a negative batch id.
    func testDecodesIndependentTransferPayload() throws {
        let r = try OTPLink.parse("otpauth-migration://offline?data=Cj8KFDEyMzQ1Njc4OTAxMjM0NTY3ODkwEhhFeGFtcGxlOmFsaWNlQGdvb2dsZS5jb20aB0V4YW1wbGUgASgBMAIKHgoKSGVsbG8h3q2%2B7xIHY291bnRlciACKAIwATisAgoFCgF4IAkQARgCIAEox5%2F%2F%2F%2F%2F%2F%2F%2F%2F%2FAQ%3D%3D")
        XCTAssertEqual(r.accounts.map(\.label), ["Example: alice@google.com", "counter"])
        XCTAssertEqual(r.accounts[0].secret, Data("12345678901234567890".utf8))
        XCTAssertEqual(r.accounts[1].type, .hotp)
        XCTAssertEqual(r.accounts[1].algorithm, .sha256)
        XCTAssertEqual(r.accounts[1].digits, 8)
        XCTAssertEqual(r.accounts[1].counter, 300)
        XCTAssertEqual(r.skipped, 1)
        XCTAssertEqual(r.batch, .init(id: -12345, index: 1, count: 2))
    }

    /// Any website can open these links, so damaged ones must fail cleanly, never crash.
    func testDamagedTransfersNeverCrash() {
        var random = SystemRandomNumberGenerator()
        let accounts = [OTPAccount(issuer: "A", name: "b", secret: Data(repeating: 7, count: 20), type: .hotp, counter: 9)]
        let link = Migration.encode(accounts)[0]
        let good = Data(base64Encoded: link.components(separatedBy: "data=")[1].removingPercentEncoding!)!
        for i in 0..<20_000 {
            var bytes = i % 4 == 0 ? Data((0..<Int.random(in: 0...60)).map { _ in UInt8.random(in: 0...255, using: &random) }) : good
            if !bytes.isEmpty, i % 4 != 0 {
                for _ in 0..<Int.random(in: 1...4) { bytes[Int.random(in: 0..<bytes.count)] = .random(in: 0...255) }
                if i % 4 == 2 { bytes = bytes.prefix(Int.random(in: 0...bytes.count)) }
            }
            let encoded = bytes.base64EncodedString().addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
            if let result = try? OTPLink.parse("otpauth-migration://offline?data=\(encoded)") {
                for a in result.accounts { XCTAssertTrue([6, 8].contains(a.code(at: .now).count)) }
            }
        }
    }

    func testTransferRoundTrip() throws {
        var accounts = (0..<23).map { OTPAccount(issuer: "I\($0)", name: "n\($0)", secret: Data((0..<20).map { _ in .random(in: 0...255) })) }
        accounts[1].type = .hotp; accounts[1].counter = 300
        accounts[2].algorithm = .sha512; accounts[2].digits = 8
        let parsed = try Migration.encode(accounts).map(OTPLink.parse)
        XCTAssertEqual(parsed.map(\.batch?.index), [0, 1, 2])
        XCTAssertEqual(parsed.map(\.batch?.count), [3, 3, 3])
        XCTAssertEqual(Set(parsed.map(\.batch?.id)).count, 1)
        let back = parsed.flatMap(\.accounts)
        XCTAssertEqual(back.map { [$0.label, $0.secret.base64EncodedString(), "\($0.type)\($0.algorithm)\($0.digits)\($0.counter)"] },
                       accounts.map { [$0.label, $0.secret.base64EncodedString(), "\($0.type)\($0.algorithm)\($0.digits)\($0.counter)"] })
    }

    /// Google Authenticator keys imports by the name field, so a username shared
    /// across sites must still give each account its own name.
    func testTransferNamesCarryIssuer() throws {
        let secret = Data(repeating: 1, count: 20)
        let accounts = ["GitHub", "Discord", "Google", ""].map { OTPAccount(issuer: $0, name: "me@example.com", secret: secret) }
        XCTAssertEqual(accounts.map(Migration.exportName),
                       ["GitHub:me@example.com", "Discord:me@example.com", "Google:me@example.com", "me@example.com"])
        let back = try OTPLink.parse(Migration.encode(accounts)[0]).accounts
        XCTAssertEqual(back.map(\.issuer), ["GitHub", "Discord", "Google", ""])
        XCTAssertEqual(back.map(\.name), Array(repeating: "me@example.com", count: 4))
    }

    @MainActor func testStore() throws {
        let store = AccountStore(vault: MemoryVault())
        let s = Base32.decode(rfcSecret)!
        XCTAssertEqual(try store.add([OTPAccount(name: "a", secret: s), OTPAccount(name: "a", secret: s)]), 1)
        XCTAssertEqual(try store.add([OTPAccount(name: "a", secret: Data([9]))]), 1)
        XCTAssertEqual(store.accounts.map(\.name), ["a", "a (2)"])
        try store.add([OTPAccount(name: "c", secret: s, type: .hotp)])
        XCTAssertEqual(try store.nextCode(store.accounts[2].id), "287082") // counter 1
        try store.move(from: [0], to: 3)
        XCTAssertEqual(store.accounts.map(\.name), ["a (2)", "c", "a"])
        try store.move(from: [2], to: 0)
        XCTAssertEqual(store.accounts.map(\.name), ["a", "a (2)", "c"])
    }

    @MainActor func testNeverOverwritesAVaultItCouldNotRead() {
        final class Broken: Vault {
            var saves = 0
            func load() throws -> [OTPAccount] { throw KeychainError(status: errSecAuthFailed) }
            func save(_ a: [OTPAccount]) { saves += 1 }
        }
        let vault = Broken()
        let store = AccountStore(vault: vault)
        XCTAssertNotNil(store.loadError)
        XCTAssertThrowsError(try store.add([OTPAccount(name: "a", secret: Data([1]))]))
        XCTAssertEqual(vault.saves, 0)
    }

    func testKeychainRoundTrip() throws {
        let vault = KeychainVault(service: "com.awwthenticator.tests.\(UUID())")
        defer { vault.destroy() }
        XCTAssertEqual(try vault.load(), [])
        var list = [OTPAccount(issuer: "X", name: "é", secret: Data([1, 2, 3]))]
        try vault.save(list)
        XCTAssertEqual(try vault.load(), list)
        list[0].name = "z"
        try vault.save(list)
        XCTAssertEqual(try vault.load(), list)
    }
}
