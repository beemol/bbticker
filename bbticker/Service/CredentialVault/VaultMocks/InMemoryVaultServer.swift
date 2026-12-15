//
//  InMemoryVaultServer.swift
//  bbticker
//
//  Test-only in-process stand-in for the vault backend. Lets the whole vault
//  flow run in tests with no server and no network.
//
//  Behaviour intentionally mirrors the Vapor contract:
//  - create is idempotent for the same auth key;
//  - authenticated writes/pulls require the stored auth key;
//  - record versions are monotonic, stale writes get a conflict;
//  - the recovery bundle is readable without a bearer key.
//

import Foundation
import LLDomain

actor InMemoryVaultServer {
    private struct StoredRecord {
        var envelope: VaultRecordEnvelope
        /// Vault-wide revision at which this record was last written.
        var revision: Int64
    }

    private struct StoredVault {
        let authKey: String
        var headVersion: Int64 = 0
        var records: [String: StoredRecord] = [:]
    }

    private var vaults: [UUID: StoredVault] = [:]
    private var recoveryBundles: [UUID: VaultRecoveryBundle] = [:]

    /// A per-connection handle that forwards to this shared store.
    nonisolated func client(for connection: VaultConnection) -> any VaultAPIClientProtocol {
        InMemoryVaultClient(server: self, connection: connection)
    }

    // MARK: - Vault lifecycle

    func createVault(_ connection: VaultConnection) throws -> VaultMetaResponse {
        if let existing = vaults[connection.vaultId] {
            guard existing.authKey == connection.authKey else {
                throw VaultTransportError.rejected(message: "vault exists with a different auth key")
            }
            return VaultMetaResponse(
                headVersion: existing.headVersion,
                schemaVersion: VaultAPIContract.schemaVersion
            )
        }

        vaults[connection.vaultId] = StoredVault(authKey: connection.authKey)
        return VaultMetaResponse(headVersion: 0, schemaVersion: VaultAPIContract.schemaVersion)
    }

    func deleteVault(_ connection: VaultConnection) throws {
        _ = try authorizedVault(connection)
        vaults.removeValue(forKey: connection.vaultId)
        recoveryBundles.removeValue(forKey: connection.vaultId)
    }

    // MARK: - Records

    func upsert(
        _ connection: VaultConnection,
        envelope: VaultRecordEnvelope
    ) throws -> UpsertVaultRecordResponse {
        var vault = try authorizedVault(connection)
        try envelope.validate()

        if let current = vault.records[envelope.recordId],
           envelope.recordVersion <= current.envelope.recordVersion {
            throw VaultTransportError.conflict(currentRecordVersion: current.envelope.recordVersion)
        }

        vault.headVersion += 1
        vault.records[envelope.recordId] = StoredRecord(
            envelope: envelope,
            revision: vault.headVersion
        )
        vaults[connection.vaultId] = vault

        return UpsertVaultRecordResponse(
            recordVersion: envelope.recordVersion,
            revision: vault.headVersion
        )
    }

    func pull(_ connection: VaultConnection, since: Int64, limit: Int) throws -> VaultPullResponse {
        let vault = try authorizedVault(connection)

        let page = vault.records.values
            .filter { $0.revision > since }
            .sorted { $0.revision < $1.revision }
            .prefix(max(0, limit))

        return VaultPullResponse(
            records: page.map(\.envelope),
            cursor: page.last?.revision ?? since,
            headVersion: vault.headVersion
        )
    }

    func meta(_ connection: VaultConnection) throws -> VaultMetaResponse {
        let vault = try authorizedVault(connection)
        return VaultMetaResponse(
            headVersion: vault.headVersion,
            schemaVersion: VaultAPIContract.schemaVersion
        )
    }

    // MARK: - Recovery

    func putRecoveryBundle(_ connection: VaultConnection, bundle: VaultRecoveryBundle) throws {
        _ = try authorizedVault(connection)
        guard bundle.vaultId == connection.vaultId else {
            throw VaultTransportError.rejected(message: "bundle vault mismatch")
        }
        try bundle.validate()
        recoveryBundles[connection.vaultId] = bundle
    }

    /// Unauthenticated: only the vault id is required, mirroring the real GET.
    func getRecoveryBundle(vaultId: UUID) throws -> VaultRecoveryBundle {
        guard vaults[vaultId] != nil else { throw VaultTransportError.notFound }
        guard let bundle = recoveryBundles[vaultId] else { throw VaultTransportError.notFound }
        return bundle
    }

    // MARK: - Test helpers

    func removeAll() {
        vaults.removeAll()
        recoveryBundles.removeAll()
    }

    // MARK: - Helpers

    private func authorizedVault(_ connection: VaultConnection) throws -> StoredVault {
        guard let vault = vaults[connection.vaultId] else {
            throw VaultTransportError.notFound
        }
        guard vault.authKey == connection.authKey else {
            throw VaultTransportError.unauthorized
        }
        return vault
    }
}

private struct InMemoryVaultClient: VaultAPIClientProtocol {
    func ping() async throws -> Bool {
        true
    }
    
    let server: InMemoryVaultServer
    let connection: VaultConnection

    func createVault() async throws -> VaultMetaResponse {
        try await server.createVault(connection)
    }

    func upsert(_ envelope: VaultRecordEnvelope) async throws -> UpsertVaultRecordResponse {
        try await server.upsert(connection, envelope: envelope)
    }

    func pull(since: Int64, limit: Int) async throws -> VaultPullResponse {
        try await server.pull(connection, since: since, limit: limit)
    }

    func meta() async throws -> VaultMetaResponse {
        try await server.meta(connection)
    }

    func deleteVault() async throws {
        try await server.deleteVault(connection)
    }

    func putRecoveryBundle(_ bundle: VaultRecoveryBundle) async throws {
        try await server.putRecoveryBundle(connection, bundle: bundle)
    }

    func getRecoveryBundle() async throws -> VaultRecoveryBundle {
        try await server.getRecoveryBundle(vaultId: connection.vaultId)
    }
}
