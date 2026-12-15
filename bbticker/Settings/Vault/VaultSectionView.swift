//
//  VaultSectionView.swift
//  bbticker
//
//  Created by Aleh Fiodarau on 12/14/26.
//

import SwiftUI
import Combine

struct VaultSectionView: View {
    @ObservedObject var viewModel: VaultSectionViewModel
    @Environment(VaultStatusStore.self) private var vaultStatus
    
    @State private var isVaultReachable = false
    @State private var isCheckingVaultReachability = false
    
    var body: some View {
        if isVaultReachable {
            VaultStatusSection(
                status: vaultStatus.status,
                vault: viewModel.vault,
                accounts: viewModel.vaultAccounts
            ) {
                Task { await viewModel.vault?.syncNow() }
            }
        } else {
            OfflineVaultView(isRefreshing: isCheckingVaultReachability) {
                checkVaultReachability()
            }
        }
    }
    
    private func checkVaultReachability() {
        guard !isCheckingVaultReachability else { return }
        isCheckingVaultReachability = true

        Task {
            guard let vault = viewModel.vault, await vault.isConfigured() else {
                isVaultReachable = true
                isCheckingVaultReachability = false
                return
            }

            isVaultReachable = await vault.isServerConnected()
            isCheckingVaultReachability = false
        }
    }
}
