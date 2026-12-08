//
//  VaultSyncState.swift
//  bbticker
//
//  Created by Aleh Fiodarau on 12/8/26.
//

import Foundation
import LLDomain

struct PendingVaultChange: Codable, Sendable, Equatable {
    enum Kind: String, Codable, Sendable {
        case upsert
        case delete
    }

    let account: String
    let recordId: String
    let kind: Kind
    let enqueuedAt: Date
}

/// What we last wrote/applied for a record, kept outside the Keychain.
struct LocalRecordMetadata: Codable, Sendable, Equatable {
    let savedAt: Date
    let exchangeCreatedAt: Date?
}

struct VaultSyncState: Codable, Sendable, Equatable {
    static let currentFormatVersion = 1

    var formatVersion: Int
    /// Last revision returned by a pull; pass as `?since=` next time.
    var cursor: Int64
    /// Highest revision ever seen. Used to detect server rollback.
    var headVersion: Int64
    /// recordId → last accepted recordVersion.
    var recordVersions: [String: Int64]
    /// Changes not yet acknowledged by the server.
    var localMetadata: [String: LocalRecordMetadata]
    var pending: [PendingVaultChange]
    var lastPulledAt: Date?

    init(
        formatVersion: Int = Self.currentFormatVersion,
        cursor: Int64 = 0,
        headVersion: Int64 = 0,
        recordVersions: [String: Int64] = [:],
        localMetadata: [String: LocalRecordMetadata] = [:],
        pending: [PendingVaultChange] = [],
        lastPulledAt: Date? = nil
    ) {
        self.formatVersion = formatVersion
        self.cursor = cursor
        self.headVersion = headVersion
        self.recordVersions = recordVersions
        self.localMetadata = localMetadata
        self.pending = pending
        self.lastPulledAt = lastPulledAt
    }

    func knownVersion(forRecord recordId: String) -> Int64 {
        recordVersions[recordId] ?? 0
    }

    mutating func enqueue(_ change: PendingVaultChange) {
        removePending(recordId: change.recordId)
        pending.append(change)
    }

    mutating func removePending(recordId: String) {
        pending.removeAll { $0.recordId == recordId }
    }
}
