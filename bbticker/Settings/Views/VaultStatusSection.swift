//
//  VaultStatusSection.swift
//  bbticker
//

import SwiftUI

struct VaultStatusSection: View {
    let status: VaultSyncStatus
    let isOnline: Bool
    let onSync: () -> Void

    private let vault: (any VaultManaging)?

    @State private var isConfigured = false
    @State private var state: VaultSetupState
    @State private var isShowingResetConfirm = false

    init(
        status: VaultSyncStatus,
        isOnline: Bool,
        vault: (any VaultManaging)?,
        accounts: [String] = [],
        onSync: @escaping () -> Void
    ) {
        self.status = status
        self.isOnline = isOnline
        self.vault = vault
        self.onSync = onSync
        self._state = State(wrappedValue: VaultSetupState(
            vault: vault,
            accounts: accounts
        ))
    }

    var body: some View {
        Section {
            if isConfigured {
                statusRow
                managementActions
            } else {
                VaultSetupForm(state: state, isOnline: isOnline)
            }

            if state.isBusy {
                ProgressView()
                    .controlSize(.small)
            }

            if let message = state.errorMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        } header: {
            Text("Vault")
        } footer: {
            Text("Sync API keys across your own devices. The server stores only encrypted data.")
                .font(.caption)
        }
        .confirmationDialog(
            "Reset the vault on this device?",
            isPresented: $isShowingResetConfirm,
            titleVisibility: .visible
        ) {
            Button("Reset", role: .destructive) {
                Task { await state.reset() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Removes the vault keys from this device. The server copy is not deleted.")
        }
        .task(id: status) {
            isConfigured = await vault?.isConfigured() ?? false
        }
        .task(id: isConfigured) {
            if isConfigured {
                _ = await state.loadCode()
            }
        }
    }

    // MARK: - Configured

    private var statusRow: some View {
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
    }

    private var managementActions: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Vault code")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Text(state.vaultCode ?? "…")
                    .font(.system(.footnote, design: .monospaced))
                    .textSelection(.enabled)
                Spacer()
                if let code = state.vaultCode {
                    ShareLink(item: code) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            }

            Button(action: onSync) {
                Label(
                    isSyncing ? "Cancel Sync" : "Sync Now",
                    systemImage: isSyncing ? "xmark.circle" : "arrow.triangle.2.circlepath"
                )
            }
            .disabled(!isOnline && !isSyncing)

            Button(role: .destructive) {
                isShowingResetConfirm = true
            } label: {
                Label("Reset Vault", systemImage: "trash")
            }
            .disabled(state.isBusy)
        }
    }

    // MARK: - Status presentation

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

// MARK: - Setup form

private struct VaultSetupForm: View {
    @Bindable var state: VaultSetupState
    let isOnline: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Setup mode", selection: $state.mode) {
                ForEach(VaultSetupState.Mode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch state.mode {
            case .create:
                TextField("Vault code", text: $state.createCode)
                    .autocorrectionDisabled()

                Text("This code is the only way to open the vault on another device. At least 12 lowercase letters or digits.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                if !state.createCode.isEmpty, VaultCode.normalized(state.createCode) == nil {
                    Text("Use only a–z and 0–9, at least 12 characters.")
                        .font(.caption2)
                        .foregroundStyle(.red)
                }

                Button {
                    Task { await state.create() }
                } label: {
                    Label("Create Vault", systemImage: "lock.shield")
                }
                .disabled(!isOnline || !state.canCreate)

            case .retrieve:
                TextField("Vault code", text: $state.code)
                    .autocorrectionDisabled()

                Button {
                    Task { await state.retrieve() }
                } label: {
                    Label("Retrieve Vault", systemImage: "arrow.down.circle")
                }
                .disabled(!isOnline || !state.canRetrieve)
            }

            if !isOnline {
                Text("Connect to the internet to set up the vault.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .onChange(of: state.mode) { _, _ in state.clearError() }
    }
}
