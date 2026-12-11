//
//  UserDefaultsVaultSyncStateStore.swift
//  bbticker
//
//  Sync bookkeeping is just a map of recordId → last version, which is not
//  secret. UserDefaults is enough and keeps it across launches.
//

import Foundation

protocol VaultSyncStateStoreProtocol: Sendable {
    func load() -> [String: Int64]
    func save(_ versions: [String: Int64])
    func delete()
}

/// `@unchecked Sendable`: `UserDefaults` is documented as thread-safe.
struct UserDefaultsVaultSyncStateStore: VaultSyncStateStoreProtocol, @unchecked Sendable {
    private let defaults: UserDefaults
    private let key: String

    init(vaultId: UUID, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.key = "vault.sync.versions.\(vaultId.uuidString)"
    }

    func load() -> [String: Int64] {
        let raw = defaults.dictionary(forKey: key) ?? [:]
        return raw.compactMapValues { value in
            if let number = value as? NSNumber { return number.int64Value }
            if let value = value as? Int64 { return value }
            return nil
        }
    }

    func save(_ versions: [String: Int64]) {
        defaults.set(versions, forKey: key)
    }

    func delete() {
        defaults.removeObject(forKey: key)
    }
}
