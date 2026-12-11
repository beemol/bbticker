//
//  VaultStatusStore.swift
//  bbticker
//
//  Created by Aleh Fiodarau on 12/9/26.
//

import Foundation
import Observation

enum VaultSyncStatus: Equatable, Sendable {
    case notConfigured
    case syncing
    case synced(lastSyncedAt: Date?)
    case failed(message: String)
}

/// UI facing vault status
protocol VaultStatusReporting: Sendable {
    func report(_ status: VaultSyncStatus) async
}

@MainActor
@Observable
final class VaultStatusStore: VaultStatusReporting {
    private(set) var status: VaultSyncStatus = .notConfigured

    func report(_ status: VaultSyncStatus) async {
        self.status = status
    }
}
