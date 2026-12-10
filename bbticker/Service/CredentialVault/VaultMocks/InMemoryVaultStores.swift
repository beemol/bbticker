//
//  InMemoryVaultStores.swift
//  bbticker
//
//  Test-only, lock-protected in-memory stores so the vault flow can run
//  without the Keychain or the filesystem.
//

import Foundation

final class InMemoryVaultSecretsStore: VaultSecretsStoreProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: VaultSecrets?

    init(_ initial: VaultSecrets? = nil) {
        self.stored = initial
    }

    func load() throws -> VaultSecrets? {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }

    func save(_ secrets: VaultSecrets) throws {
        try secrets.validate()
        lock.lock()
        defer { lock.unlock() }
        stored = secrets
    }

    func delete() throws {
        lock.lock()
        defer { lock.unlock() }
        stored = nil
    }
}

final class InMemoryVaultSyncStateStore: VaultSyncStateStoreProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var state = VaultSyncState()

    func load() throws -> VaultSyncState {
        lock.lock()
        defer { lock.unlock() }
        return state
    }

    func save(_ state: VaultSyncState) throws {
        lock.lock()
        defer { lock.unlock() }
        self.state = state
    }

    func delete() throws {
        lock.lock()
        defer { lock.unlock() }
        state = VaultSyncState()
    }
}
