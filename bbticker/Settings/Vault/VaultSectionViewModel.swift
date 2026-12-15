//
//  VaultSectionViewModel.swift
//  bbticker
//
//  Created by Aleh Fiodarau on 12/14/26.
//

import SwiftUI
import Combine

@MainActor
class VaultSectionViewModel: ObservableObject {
    let vault: (any VaultManaging)?
    var vaultAccounts: [String]
    
    @Published private(set) var isVaultReachable = false
    @Published private(set) var isCheckingVaultReachability = false
    
    init(vault: (any VaultManaging)?, vaultAccounts: [String]) {
        self.vault = vault
        self.vaultAccounts = vaultAccounts
    }
    
    func checkVaultReachability() {
        guard !isCheckingVaultReachability else { return }
        isCheckingVaultReachability = true

        Task {
            guard let vault = vault, await vault.isConfigured() else {
                isVaultReachable = true
                isCheckingVaultReachability = false
                return
            }

            isVaultReachable = await vault.isServerConnected()
            isCheckingVaultReachability = false
        }
    }
}
