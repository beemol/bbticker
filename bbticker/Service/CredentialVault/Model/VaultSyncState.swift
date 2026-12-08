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
    var pending: [PendingVaultChange]
    var lastPulledAt: Date?

    init(
        formatVersion: Int = Self.currentFormatVersion,
        cursor: Int64 = 0,
        headVersion: Int64 = 0,
        recordVersions: [String: Int64] = [:],
        pending: [PendingVaultChange] = [],
        lastPulledAt: Date? = nil
    ) {
        self.formatVersion = formatVersion
        self.cursor = cursor
        self.headVersion = headVersion
        self.recordVersions = recordVersions
        self.pending = pending
        self.lastPulledAt = lastPulledAt
    }

    func knownVersion(forRecord recordId: String) -> Int64 {
        recordVersions[recordId] ?? 0
    }

    mutating func recordApplied(_ envelope: VaultRecordEnvelope, headVersion: Int64) {
        recordVersions[envelope.recordId] = max(
            recordVersions[envelope.recordId] ?? 0,
            envelope.recordVersion
        )
        self.headVersion = max(self.headVersion, headVersion)
    }
}
