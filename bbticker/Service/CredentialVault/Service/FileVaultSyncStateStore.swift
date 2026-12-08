//
//  FileVaultSyncStateStore.swift
//  bbticker
//
//  Created by Aleh Fiodarau on 12/8/26.
//

import Foundation

enum VaultSyncStateStoreError: Error, Equatable {
    case corruptData
    case writeFailed
}

/*
 push(account):
     payload  = build from Keychain (+ metadata)
     version  = state.knownVersion(recordId) + 1
     loop:
         envelope = crypto.seal(payload, recordId, version, deleted: payload.isDeleted)
         client.upsert(envelope)
         on .conflict(current): version = current + 1; retry (max 3)
         on network: enqueue PendingVaultChange; stop
         on success: state.recordVersions[recordId] = response.recordVersion; save state

 pull():
     response = client.pull(since: state.cursor)
     guard response.headVersion >= state.headVersion else -> rollback detected
     for envelope in response.records:
         payload = decode(crypto.open(envelope))
         guard payload.account is known, envelope.deleted == payload.isDeleted
         apply according to freshness (exchangeCreatedAt, then savedAt)
         state.recordVersions[recordId] = envelope.recordVersion
     state.cursor = response.cursor; state.headVersion = response.headVersion
     save state
 */

protocol VaultSyncStateStoreProtocol: Sendable {
    func load() throws -> VaultSyncState
    func save(_ state: VaultSyncState) throws
    func delete() throws
}

struct FileVaultSyncStateStore: VaultSyncStateStoreProtocol {
    private let fileURL: URL

    init(vaultId: UUID, directory: URL? = nil) {
        let baseDirectory = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: Bundle.main.bundleIdentifier ?? "bbticker", directoryHint: .isDirectory)

        self.fileURL = baseDirectory
            .appending(path: "vault-sync-\(vaultId.uuidString).json")
    }

    func load() throws -> VaultSyncState {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return VaultSyncState()
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            throw VaultSyncStateStoreError.corruptData
        }
        do {
            return try JSONDecoder().decode(VaultSyncState.self, from: data)
        } catch {
            throw VaultSyncStateStoreError.corruptData
        }
    }

    func save(_ state: VaultSyncState) throws {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let data = try JSONEncoder().encode(state)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            throw VaultSyncStateStoreError.writeFailed
        }
    }

    func delete() throws {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            try FileManager.default.removeItem(at: fileURL)
        } catch {
            throw VaultSyncStateStoreError.writeFailed
        }
    }
}
