//
//  VaultSyncStatus.swift
//  bbticker
//
//  Created by Aleh Fiodarau on 12/9/26.
//

import Foundation

enum VaultSyncStatus: Equatable, Sendable {
    case notConfigured
    case syncing
    case synced(lastSyncedAt: Date?)
    case failed(message: String)
}

protocol VaultStatusReporting: Sendable {
    func report(_ status: VaultSyncStatus) async
}
