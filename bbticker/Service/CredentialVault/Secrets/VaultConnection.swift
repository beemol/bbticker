//
//  VaultConnection.swift
//  bbticker
//
//  Created by Aleh Fiodarau on 12/7/26.
//

import Foundation

struct VaultConnection: Sendable, Equatable {
    let baseURL: URL
    let vaultId: UUID
    let authKey: String
}

extension VaultSecrets {
    var connection: VaultConnection {
        VaultConnection(baseURL: endpoint, vaultId: vaultId, authKey: authKey)
    }
}
