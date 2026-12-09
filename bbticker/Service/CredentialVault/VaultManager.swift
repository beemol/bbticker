//
//  VaultManagerError.swift
//  bbticker
//
//  Created by Aleh Fiodarau on 12/9/26.
//

import Foundation
import CryptoKit
import LLApiService
import LLCore
import LLDomain

enum VaultManagerError: Error, Equatable {
    case alreadyConfigured
    case notConfigured
}

protocol VaultManaging: Sendable {
    func isConfigured() async -> Bool
    func createVault(endpoint: URL, accounts: [String]) async throws
    func join(invitation: String) async throws
    func makeInvitation() async throws -> String
    func syncNow() async
    func reset() async throws
    /// Fire-and-forget hooks used by the UI after local mutations.
    func credentialSaved(account: String)
    func credentialDeleted(account: String)
}

actor VaultManager: VaultManaging {
    typealias ClientFactory = (VaultConnection) -> any VaultAPIClientProtocol
    typealias StateStoreFactory = (UUID) -> any VaultSyncStateStoreProtocol

    private let secretsStore: any VaultSecretsStoreProtocol
    private let credentials: any CredentialManagerProtocol
    private let clientFactory: ClientFactory
    private let stateStoreFactory: StateStoreFactory
    private let logger: LogsProtocol?
    private let analytics: (any AnalyticsManagerProtocol)?

    private var secrets: VaultSecrets?
    private var sync: VaultSyncService?

    init(
        secretsStore: any VaultSecretsStoreProtocol,
        credentials: any CredentialManagerProtocol,
        urlSession: URLSessionProtocol,
        logger: LogsProtocol? = nil,
        analytics: (any AnalyticsManagerProtocol)? = nil,
        clientFactory: ClientFactory? = nil,
        stateStoreFactory: StateStoreFactory? = nil
    ) {
        self.secretsStore = secretsStore
        self.credentials = credentials
        self.logger = logger
        self.analytics = analytics
        self.clientFactory = clientFactory ?? { connection in
            VaultAPIClient(connection: connection, urlSession: urlSession, logger: logger, analytics: analytics)
        }
        self.stateStoreFactory = stateStoreFactory ?? { vaultId in
            FileVaultSyncStateStore(vaultId: vaultId)
        }
    }

    // MARK: - Lifecycle

    func isConfigured() async -> Bool {
        currentSecrets() != nil
    }

    func createVault(endpoint: URL, accounts: [String]) async throws {
        guard currentSecrets() == nil else { throw VaultManagerError.alreadyConfigured }

        let masterKey = VaultCrypto.generateMasterKey()
        let newSecrets = VaultSecrets(
            vaultId: UUID(),
            masterKey: masterKey.withUnsafeBytes { Data($0) },
            authKey: VaultCrypto.generateAuthKey(),
            endpoint: endpoint
        )
        try newSecrets.validate()

        // Create on the server first; persist locally only once it exists.
        let client = clientFactory(newSecrets.connection)
        _ = try await client.createVault()
        try secretsStore.save(newSecrets)

        self.secrets = newSecrets
        let service = try VaultSyncService(
            secrets: newSecrets,
            client: client,
            stateStore: stateStoreFactory(newSecrets.vaultId),
            credentials: credentials
        )
        self.sync = service

        // Upload whatever this device already has.
        for account in accounts {
            try? await service.push(account: account)
        }
    }

    func join(invitation: String) async throws {
        guard currentSecrets() == nil else { throw VaultManagerError.alreadyConfigured }

        let accepted = try await SharedSecretInvitationAccepter().accept(invitation: invitation)
        let service = try VaultSyncService(
            secrets: accepted,
            client: clientFactory(accepted.connection),
            stateStore: stateStoreFactory(accepted.vaultId),
            credentials: credentials
        )

        // Verify access before persisting: a bad code must not leave half-configuration.
        _ = try await service.pull()
        try secretsStore.save(accepted)

        self.secrets = accepted
        self.sync = service
    }

    func makeInvitation() async throws -> String {
        guard let secrets = currentSecrets() else { throw VaultManagerError.notConfigured }
        return try await SharedSecretInvitationProvider(secrets: secrets).makeInvitation()
    }

    func reset() async throws {
        if let secrets {
            try? stateStoreFactory(secrets.vaultId).delete()
        }
        try secretsStore.delete()
        secrets = nil
        sync = nil
    }

    // MARK: - Sync hooks

    func syncNow() async {
        guard let service = try? getSyncService() else { return }

        await service.drainPending()
        do {
            _ = try await service.pull()
        } catch {
            logger?.log(
                type: .error,
                message: "Vault sync failed: \(String(describing: error))",
                category: .api
            )
        }
    }

    /// Deliberately nonisolated + non-async so save/delete UI never waits on the network.
    nonisolated func credentialSaved(account: String) {
        Task { await self.push(account: account) }
    }

    nonisolated func credentialDeleted(account: String) {
        Task { await self.delete(account: account) }
    }

    // MARK: - Internals

    private func push(account: String) async {
        guard let service = try? getSyncService() else { return }
        try? await service.push(account: account)
    }

    private func delete(account: String) async {
        guard let service = try? getSyncService() else { return }
        try? await service.delete(account: account)
    }

    private func currentSecrets() -> VaultSecrets? {
        if let secrets { return secrets }
        let loaded = try? secretsStore.load()
        secrets = loaded
        return loaded
    }

    private func getSyncService() throws -> VaultSyncService {
        if let sync { return sync }
        guard let secrets = currentSecrets() else {
            throw VaultManagerError.notConfigured
        }
        let service = try VaultSyncService(
            secrets: secrets,
            client: clientFactory(secrets.connection),
            stateStore: stateStoreFactory(secrets.vaultId),
            credentials: credentials
        )
        sync = service
        return service
    }
}
