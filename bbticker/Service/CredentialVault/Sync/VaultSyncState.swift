//
//  VaultSyncState.swift
//  bbticker
//
//  Created by Aleh Fiodarau on 12/8/26.
//

import Foundation
import LLDomain

/// What we last wrote/applied for a record, kept outside the Keychain.
struct LocalRecordMetadata: Codable, Sendable, Equatable {
    let savedAt: Date
    let exchangeCreatedAt: Date?
}

struct VaultSyncState: Codable, Sendable, Equatable {
    /// Bumped from 1 when the offline outbox was removed.
    static let currentFormatVersion = 3

    var formatVersion: Int
    /// Last revision returned by a pull; pass as `?since=` next time.
    var cursor: Int64
    /// Highest revision ever seen. Used to detect server rollback.
    var headVersion: Int64
    /// recordId → last accepted recordVersion.
    var recordVersions: [String: Int64]
    /// recordId → metadata of the last local/remote record applied.
    var localMetadata: [String: LocalRecordMetadata]
    var lastPulledAt: Date?

    init(
        formatVersion: Int = Self.currentFormatVersion,
        cursor: Int64 = 0,
        headVersion: Int64 = 0,
        recordVersions: [String: Int64] = [:],
        localMetadata: [String: LocalRecordMetadata] = [:],
        lastPulledAt: Date? = nil
    ) {
        self.formatVersion = formatVersion
        self.cursor = cursor
        self.headVersion = headVersion
        self.recordVersions = recordVersions
        self.localMetadata = localMetadata
        self.lastPulledAt = lastPulledAt
    }

    func knownVersion(forRecord recordId: String) -> Int64 {
        recordVersions[recordId] ?? 0
    }
}
