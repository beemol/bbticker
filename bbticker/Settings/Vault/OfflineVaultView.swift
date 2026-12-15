//
//  OfflineVaultView.swift
//  bbticker
//
//  Created by Aleh Fiodarau on 12/14/26.
//

import SwiftUI

struct OfflineVaultView: View {
    let isRefreshing: Bool
    let refresh: () -> Void

    var body: some View {
        Section("Vault") {
            VStack(alignment: .leading, spacing: 12) {
                Label("Vault server unavailable", systemImage: "icloud.slash")
                    .font(.callout)

                Text("Check your connection or try again later.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Button(action: refresh) {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .disabled(isRefreshing)
            }
            .padding(.vertical, 4)

            if isRefreshing {
                ProgressView()
                    .controlSize(.small)
            }
        }
    }
}
