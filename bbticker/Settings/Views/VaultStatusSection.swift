//
//  VaultStatusSection.swift
//  bbticker
//

import SwiftUI

struct VaultStatusSection: View {
    let status: VaultSyncStatus
    let isOnline: Bool
    let onSync: () -> Void

    var body: some View {
        Section("Vault") {
            HStack(alignment: .top, spacing: 10) {
                statusIcon

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.callout)
                    if let detail {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()
            }

            if status != .notConfigured {
                Button(action: onSync) {
                    Label(
                        isSyncing ? "Cancel Sync" : "Sync Now",
                        systemImage: isSyncing ? "xmark.circle" : "arrow.triangle.2.circlepath"
                    )
                }
                .disabled(!isOnline && !isSyncing)
            }
        }
    }

    // MARK: - Presentation

    private var isSyncing: Bool {
        if case .syncing = status { return true }
        return false
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch status {
        case .notConfigured:
            Image(systemName: "icloud.slash")
        case .syncing:
            ProgressView()
                .controlSize(.small)
        case .synced:
            Image(systemName: "checkmark.icloud")
        case .failed:
            Image(systemName: "exclamationmark.icloud")
        }
    }

    private var title: String {
        switch status {
        case .notConfigured:
            return "Not set up"
        case .syncing:
            return "Syncing…"
        case .synced:
            return "Synced"
        case .failed:
            return "Sync failed"
        }
    }

    private var detail: String? {
        switch status {
        case .synced(let lastSyncedAt):
            guard let lastSyncedAt else { return "Not synced yet" }
            return lastSyncedAt.formatted(.relative(presentation: .named))
        case .failed(let message):
            return message
        case .notConfigured, .syncing:
            return nil
        }
    }
}
