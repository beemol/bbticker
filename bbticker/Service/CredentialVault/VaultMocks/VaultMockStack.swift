//
//  VaultMockStack.swift
//  bbticker
//
//  One-line mock composition for the vault: in-process backend plus in-memory
//  vault stores. Swap it into the composition root when you want the whole
//  flow to run with mocked data instead of the real server/Keychain.
//

import Foundation
import LLDomain

enum VaultMockStack {
    /// Shared so every client the manager creates talks to the same store.
    static let server = InMemoryVaultServer()
    static let secretsStore = InMemoryVaultSecretsStore()
    static let syncStateStore = InMemoryVaultSyncStateStore()

    /// Vault manager backed by the in-memory server.
    /// Pass the app's credential manager so the vault syncs exactly what the
    /// Settings UI saves. Use `InMemoryCredentialManager()` for a Keychain-free run.
    static func makeManager(
        credentials: any CredentialManagerProtocol,
        statusReporter: (any VaultStatusReporting)? = nil
    ) -> VaultManager {
        VaultManager(
            secretsStore: secretsStore,
            credentials: credentials,
            statusReporter: statusReporter,
            clientFactory: { server.client(for: $0) },
            stateStoreFactory: { _ in syncStateStore }
        )
    }
}
