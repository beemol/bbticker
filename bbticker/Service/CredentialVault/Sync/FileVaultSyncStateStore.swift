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
     seal, client.upsert(envelope)
     on .conflict(current): version = current + 1, retry (max 3)
     on success: state.recordVersions[recordId] = response.recordVersion; save state
     on failure: throw — there is no outbox

 pull():
     response = client.pull(since: state.cursor)
     guard response.headVersion >= state.headVersion else -> rollback detected
     for each newer envelope: open, validate, apply if newer than local metadata
     state.cursor = response.cursor; save state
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
