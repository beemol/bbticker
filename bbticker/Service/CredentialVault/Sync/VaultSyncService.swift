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

protocol VaultSyncServiceProtocol: Sendable {
    func push(account: String) async throws
    func delete(account: String) async throws
    @discardableResult func pull() async throws -> Int
    func drainPending() async
}

actor VaultSyncService: VaultSyncServiceProtocol {
    private let crypto: VaultCrypto
    private let client: any VaultAPIClientProtocol
    private let stateStore: any VaultSyncStateStoreProtocol
    private let credentials: any CredentialManagerProtocol
    private let deviceId: String
    private let now: @Sendable () -> Date

    /// Write-through cache of the JSON state file.
    private var cachedState: VaultSyncState?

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
            stateStore: FileVaultSyncStateStore(vaultId: secrets.vaultId),
            credentials: credentials,
            deviceId: deviceId,
            now: now
        )
    }

    // MARK: - Push

    func push(account: String) async throws {
        var state = loadState()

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

        try await upload(payload, state: &state)
        try persist(state)
    }

    func delete(account: String) async throws {
        var state = loadState()
        let payload = VaultRecordPayload(deleting: account, deletedAt: now())
        try await upload(payload, state: &state)
        try persist(state)
    }

    /// Shared upload path: seal, send, re-seal on conflict, queue on transient failure.
    private func upload(_ payload: VaultRecordPayload, state: inout VaultSyncState, maxAttempts: Int = 3) async throws {
        let recordId = crypto.recordID(forAccount: payload.account)
        let plaintext = try JSONEncoder().encode(payload)
        var version = state.knownVersion(forRecord: recordId) + 1

        for attempt in 1...maxAttempts {
            let envelope = try crypto.seal(
                plaintext,
                recordID: recordId,
                recordVersion: version,
                deleted: payload.isDeleted
            )

            do {
                let response = try await client.upsert(envelope)
                state.recordVersions[recordId] = response.recordVersion
                state.removePending(recordId: recordId)
                if let credential = payload.credential {
                    state.localMetadata[recordId] = LocalRecordMetadata(
                        savedAt: credential.savedAt,
                        exchangeCreatedAt: credential.exchangeCreatedAt
                    )
                } else {
                    state.localMetadata.removeValue(forKey: recordId)
                }
                return
            } catch let error as VaultTransportError {
                if case .conflict(let current) = error {
                    guard attempt < maxAttempts else {
                        throw VaultSyncError.conflictRetriesExhausted(recordId: recordId)
                    }
                    version = current + 1
                    continue
                }

                if isTransient(error) {
                    state.enqueue(
                        PendingVaultChange(
                            account: payload.account,
                            recordId: recordId,
                            kind: payload.isDeleted ? .delete : .upsert,
                            enqueuedAt: now()
                        )
                    )
                    try persist(state)
                }
                throw error
            } catch {
                if error is URLError {
                    state.enqueue(
                        PendingVaultChange(
                            account: payload.account,
                            recordId: recordId,
                            kind: payload.isDeleted ? .delete : .upsert,
                            enqueuedAt: now()
                        )
                    )
                    try persist(state)
                }
                throw error
            }
        }

        throw VaultSyncError.conflictRetriesExhausted(recordId: recordId)
    }

    // MARK: - Pull

    @discardableResult
    func pull() async throws -> Int {
        var state = loadState()
        let response = try await client.pull(since: state.cursor, limit: 500)

        // A server restored from an old backup must not silently resurrect deleted keys.
        guard response.headVersion >= state.headVersion else {
            throw VaultSyncError.rollbackDetected(
                knownHead: state.headVersion,
                serverHead: response.headVersion
            )
        }

        var applied = 0

        for envelope in response.records {
            // Already applied (or a newer local write exists).
            guard envelope.recordVersion > state.knownVersion(forRecord: envelope.recordId) else {
                continue
            }
            guard envelope.keyVersion == crypto.keyVersion else {
                // Rotation isn't implemented yet; fail loudly instead of skipping and advancing the cursor.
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
                if shouldAccept(incoming, recordId: envelope.recordId, state: state) {
                    let result = await credentials.saveCredentials(
                        key: incoming.apiKey,
                        secret: incoming.apiSecret,
                        passphrase: incoming.passphrase,
                        forAccount: payload.account
                    )
                    if case .failed(let status) = result {
                        throw VaultSyncError.credentialWriteFailed(account: payload.account, status: status)
                    }
                    state.localMetadata[envelope.recordId] = LocalRecordMetadata(
                        savedAt: incoming.savedAt,
                        exchangeCreatedAt: incoming.exchangeCreatedAt
                    )
                    state.removePending(recordId: envelope.recordId)
                } else {
                    // Local copy is newer: push it back so the server converges.
                    state.enqueue(
                        PendingVaultChange(
                            account: payload.account,
                            recordId: envelope.recordId,
                            kind: .upsert,
                            enqueuedAt: now()
                        )
                    )
                }
            } else if let deletedAt = payload.deletedAt {
                if shouldAcceptDeletion(deletedAt, recordId: envelope.recordId, state: state) {
                    let status = await credentials.deleteCredentials(forAccount: payload.account)
                    if status != errSecSuccess && status != errSecItemNotFound {
                        throw VaultSyncError.credentialDeleteFailed(account: payload.account, status: status)
                    }
                    state.localMetadata.removeValue(forKey: envelope.recordId)
                    state.removePending(recordId: envelope.recordId)
                } else {
                    // Deletion is older than the local credential: restore it.
                    state.enqueue(
                        PendingVaultChange(
                            account: payload.account,
                            recordId: envelope.recordId,
                            kind: .upsert,
                            enqueuedAt: now()
                        )
                    )
                }
            }

            state.recordVersions[envelope.recordId] = envelope.recordVersion
            applied += 1
        }

        state.cursor = response.cursor
        state.headVersion = max(state.headVersion, response.headVersion)
        state.lastPulledAt = now()
        try persist(state)

        return applied
    }

    // MARK: - Outbox

    /// Drains queued intents one by one. Stops on the first failure: transient
    /// failures stay queued, permanent ones need the user (re-pair, update, etc.).
    func drainPending() async {
        var state = loadState()
        
        guard !state.pending.isEmpty else { return }

        for change in state.pending {
            do {
                switch change.kind {
                case .upsert:
                    if let local = try? await credentials.getCredentials(forAccount: change.account) {
                        let payload = VaultRecordPayload(
                            credential: CredentialPayload(
                                credentials: local,
                                savedAt: now(),
                                sourceDeviceId: deviceId
                            ),
                            account: change.account
                        )
                        try await upload(payload, state: &state)
                    } else {
                        // Credential was removed locally after the upsert was queued.
                        state.removePending(recordId: change.recordId)
                    }
                case .delete:
                    let payload = VaultRecordPayload(
                        deleting: change.account,
                        deletedAt: change.enqueuedAt
                    )
                    try await upload(payload, state: &state)
                }
            } catch {
                try? persist(state)
                return
            }
        }

        try? persist(state)
    }

    // MARK: - Freshness

    private func shouldAccept(
        _ incoming: CredentialPayload,
        recordId: String,
        state: VaultSyncState
    ) -> Bool {
        guard let local = state.localMetadata[recordId] else {
            return true // nothing local to compare: accept
        }

        // Exchange creation date is authoritative when both sides have it.
        if let localCreated = local.exchangeCreatedAt,
           let incomingCreated = incoming.exchangeCreatedAt,
           localCreated != incomingCreated {
            return incomingCreated > localCreated
        }

        // Otherwise fall back to local save time.
        if local.savedAt != incoming.savedAt {
            return incoming.savedAt > local.savedAt
        }

        return true
    }

    private func shouldAcceptDeletion(
        _ deletedAt: Date,
        recordId: String,
        state: VaultSyncState
    ) -> Bool {
        guard let local = state.localMetadata[recordId] else {
            return true
        }
        return deletedAt >= local.savedAt
    }

    // MARK: - Helpers

    private func isTransient(_ error: VaultTransportError) -> Bool {
        switch error {
        case .server(let status, _):
            return status >= 500
        case .invalidResponse:
            return true
        default:
            return false
        }
    }

    /// Missing or incompatible state is reset: cursor 0 means the next pull
    /// re-reads every record, which is safe and idempotent.
    private func loadState() -> VaultSyncState {
        if let cachedState { return cachedState }
        do {
            let loaded = try stateStore.load()
            cachedState = loaded
            return loaded
        } catch {
            try? stateStore.delete()
            let fresh = VaultSyncState()
            cachedState = fresh
            return fresh
        }
    }

    private func persist(_ state: VaultSyncState) throws {
        try stateStore.save(state)
        cachedState = state
    }
}
