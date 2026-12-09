//
//  VaultStatusStore.swift
//  bbticker
//
//  Created by Aleh Fiodarau on 12/9/26.
//

import Foundation
import Observation

@MainActor
@Observable
final class VaultStatusStore: VaultStatusReporting {
    private(set) var status: VaultSyncStatus = .notConfigured

    func report(_ status: VaultSyncStatus) async {
        self.status = status
    }
}
