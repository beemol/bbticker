//
//  VaultSyncService.swift
//  bbticker
//
//  Created by Aleh Fiodarau on 12/8/26.
//

import Foundation
import Security
import LLApiService
import LLCore
import LLDomain

enum VaultSyncError: Error, Equatable {
    case conflictRetriesExhausted(recordId: String)
    case unsupportedKeyVersion(recordId: String, found: Int)
    case recordOpenFailed(recordId: String)
    case invalidPayload(recordId: String)
    case payloadMismatch(recordId: String)
    case credentialWriteFailed(account: String, status: OSStatus)
    case credentialDeleteFailed(account: String, status: OSStatus)
}

protocol VaultSyncServiceProtocol: Sendable {
    func push(account: String) async throws
    func delete(account: String) async throws
    @discardableResult func pull() async throws -> Int
}

actor VaultSyncService: VaultSyncServiceProtocol {
    private let crypto: VaultCrypto
    private let client: any VaultAPIClientProtocol
    private let stateStore: any VaultSyncStateStoreProtocol
    private let credentials: any CredentialManagerProtocol
    private let deviceId: String
    private let now: @Sendable () -> Date

    init(
        secrets: VaultSecrets,
        client: any VaultAPIClientProtocol,
        stateStore: any VaultSyncStateStoreProtocol,
        credentials: any CredentialManagerProtocol,
        deviceId: String = DeviceIdentity.current,
        now: @escaping @Sendable () -> Date = { Date() }
    ) throws {
        self.crypto = try secrets.makeCrypto()
        self.client = client
        self.stateStore = stateStore
        self.credentials = credentials
        self.deviceId = deviceId
        self.now = now
    }

    /// Convenience wiring used by the app.
    init(
        secrets: VaultSecrets,
        urlSession: URLSessionProtocol,
        credentials: any CredentialManagerProtocol,
        logger: LogsProtocol? = nil,
        analytics: (any AnalyticsManagerProtocol)? = nil,
        deviceId: String = DeviceIdentity.current,
        now: @escaping @Sendable () -> Date = { Date() }
    ) throws {
        try self.init(
            secrets: secrets,
            client: VaultAPIClient(
                connection: secrets.connection,
                urlSession: urlSession,
                logger: logger,
                analytics: analytics
            ),
            stateStore: UserDefaultsVaultSyncStateStore(vaultId: secrets.vaultId),
            credentials: credentials,
            deviceId: deviceId,
            now: now
        )
    }

    // MARK: - Push

    func push(account: String) async throws {
        guard let local = try? await credentials.getCredentials(forAccount: account) else {
            // Nothing local to upload. Deletions are requested explicitly via `delete`.
            return
        }

        let payload = VaultRecordPayload(
            credential: CredentialPayload(
                credentials: local,
                savedAt: now(),
                sourceDeviceId: deviceId
            ),
            account: account
        )

        var versions = stateStore.load()
        try await upload(payload, versions: &versions)
        stateStore.save(versions)
    }

    func delete(account: String) async throws {
        let payload = VaultRecordPayload(deleting: account, deletedAt: now())
        var versions = stateStore.load()
        try await upload(payload, versions: &versions)
        stateStore.save(versions)
    }

    /// Shared upload path: seal, send, re-seal on conflict. Failures are thrown — no outbox.
    private func upload(_ payload: VaultRecordPayload, versions: inout [String: Int64], maxAttempts: Int = 3) async throws {
        let recordId = crypto.recordID(forAccount: payload.account)
        let plaintext = try JSONEncoder().encode(payload)
        var version = (versions[recordId] ?? 0) + 1

        for attempt in 1...maxAttempts {
            let envelope = try crypto.seal(
                plaintext,
                recordID: recordId,
                recordVersion: version,
                deleted: payload.isDeleted
            )

            do {
                let response = try await client.upsert(envelope)
                versions[recordId] = response.recordVersion
                return
            } catch let error as VaultTransportError {
                if case .conflict(let current) = error {
                    guard attempt < maxAttempts else {
                        throw VaultSyncError.conflictRetriesExhausted(recordId: recordId)
                    }
                    version = current + 1
                    continue
                }
                throw error
            }
        }

        throw VaultSyncError.conflictRetriesExhausted(recordId: recordId)
    }

    // MARK: - Pull

    @discardableResult
    func pull() async throws -> Int {
        var versions = stateStore.load()
        // Full pull: vaults hold a handful of records, and the stored versions
        // filter out the ones we've already applied.
        let response = try await client.pull(since: 0, limit: 500)

        var applied = 0

        for envelope in response.records {
            // Already applied.
            guard envelope.recordVersion > (versions[envelope.recordId] ?? 0) else {
                continue
            }
            guard envelope.keyVersion == crypto.keyVersion else {
                // Rotation isn't implemented yet; fail loudly instead of skipping it.
                throw VaultSyncError.unsupportedKeyVersion(
                    recordId: envelope.recordId,
                    found: envelope.keyVersion
                )
            }

            let plaintext: Data
            do {
                plaintext = try crypto.open(envelope)
            } catch {
                throw VaultSyncError.recordOpenFailed(recordId: envelope.recordId)
            }

            let payload: VaultRecordPayload
            do {
                payload = try JSONDecoder().decode(VaultRecordPayload.self, from: plaintext)
                try payload.validate()
            } catch {
                throw VaultSyncError.invalidPayload(recordId: envelope.recordId)
            }

            guard payload.isDeleted == envelope.deleted else {
                throw VaultSyncError.payloadMismatch(recordId: envelope.recordId)
            }

            if let incoming = payload.credential {
                let result = await credentials.saveCredentials(
                    key: incoming.apiKey,
                    secret: incoming.apiSecret,
                    passphrase: incoming.passphrase,
                    forAccount: payload.account
                )
                if case .failed(let status) = result {
                    throw VaultSyncError.credentialWriteFailed(account: payload.account, status: status)
                }
            } else if payload.deletedAt != nil {
                let status = await credentials.deleteCredentials(forAccount: payload.account)
                if status != errSecSuccess && status != errSecItemNotFound {
                    throw VaultSyncError.credentialDeleteFailed(account: payload.account, status: status)
                }
            }

            versions[envelope.recordId] = envelope.recordVersion
            applied += 1
        }

        stateStore.save(versions)

        return applied
    }
}
