import Foundation

public enum StoreError: LocalizedError {
    case notLoaded
    public var errorDescription: String? { "Accounts haven't loaded." }
}

/// The account list. Every change is saved before it is shown.
@MainActor
public final class AccountStore: ObservableObject {
    @Published public private(set) var accounts: [OTPAccount] = []
    @Published public private(set) var loadError: String?
    private let vault: Vault
    private var loaded = false

    public init(vault: Vault) {
        self.vault = vault
        reload()
    }

    public func reload() {
        do {
            accounts = try vault.load()
            loaded = true
            loadError = nil
        } catch {
            // Stay read-only: saving now would overwrite the accounts we failed to read.
            loaded = false
            loadError = error.localizedDescription
        }
    }

    private func commit(_ new: [OTPAccount]) throws {
        guard loaded else { throw StoreError.notLoaded }
        try vault.save(new)
        accounts = new
    }

    /// Adds accounts, ignoring exact repeats and never overwriting an existing one.
    /// Returns how many were new.
    @discardableResult
    public func add(_ incoming: [OTPAccount]) throws -> Int {
        var list = accounts
        for var account in incoming {
            let sameLabel = { (a: OTPAccount) in a.issuer == account.issuer && a.name == account.name }
            if list.contains(where: { $0.secret == account.secret && $0.type == account.type && sameLabel($0) }) { continue }
            let base = account.name
            var n = 2
            while list.contains(where: { $0.issuer == account.issuer && $0.name == account.name }) {
                account.name = base.isEmpty ? "(\(n))" : "\(base) (\(n))"
                n += 1
            }
            list.append(account)
        }
        let added = list.count - accounts.count
        if added > 0 || !loaded { try commit(list) }
        return added
    }

    public func rename(_ id: UUID, issuer: String, name: String) throws {
        var list = accounts
        guard let i = list.firstIndex(where: { $0.id == id }) else { return }
        list[i].issuer = issuer
        list[i].name = name
        try commit(list)
    }

    public func remove(_ id: UUID) throws { try commit(accounts.filter { $0.id != id }) }

    public func move(from source: IndexSet, to destination: Int) throws {
        let moving = source.map { accounts[$0] }
        var list = accounts
        for i in source.reversed() { list.remove(at: i) }
        list.insert(contentsOf: moving, at: destination - source.count(in: 0..<destination))
        try commit(list)
    }

    /// Advances a counter-based account and returns its new code.
    public func nextCode(_ id: UUID) throws -> String? {
        var list = accounts
        guard let i = list.firstIndex(where: { $0.id == id }), list[i].type == .hotp else { return nil }
        list[i].counter += 1
        try commit(list)
        return list[i].code(counter: UInt64(list[i].counter))
    }
}
