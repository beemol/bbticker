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
    @State private var isShowingCode = false
    @State private var isShowingChangePassword = false
    @State private var isShowingResetConfirm = false

    init(
        status: VaultSyncStatus,
        isOnline: Bool,
        vault: (any VaultManaging)?,
        accounts: [String] = [],
        endpoint: URL = VaultConfig.baseURL,
        onSync: @escaping () -> Void
    ) {
        self.status = status
        self.isOnline = isOnline
        self.vault = vault
        self.onSync = onSync
        self._state = State(wrappedValue: VaultSetupState(
            vault: vault,
            accounts: accounts,
            endpoint: endpoint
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
        .sheet(isPresented: $isShowingCode) {
            VaultCodeSheet(code: state.vaultCode ?? "")
        }
        .sheet(isPresented: $isShowingChangePassword) {
            VaultChangePasswordForm(state: state)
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
            Button(action: onSync) {
                Label(
                    isSyncing ? "Cancel Sync" : "Sync Now",
                    systemImage: isSyncing ? "xmark.circle" : "arrow.triangle.2.circlepath"
                )
            }
            .disabled(!isOnline && !isSyncing)

            Button {
                Task {
                    if await state.loadCode() {
                        isShowingCode = true
                    }
                }
            } label: {
                Label("Show Vault Code", systemImage: "qrcode")
            }
            .disabled(state.isBusy)

            Button {
                isShowingChangePassword = true
            } label: {
                Label("Change Password", systemImage: "key")
            }
            .disabled(!isOnline || state.isBusy)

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
                SecureField("Vault password", text: $state.password)
                SecureField("Confirm password", text: $state.confirmPassword)

                Button {
                    Task { await state.create() }
                } label: {
                    Label("Create Vault", systemImage: "lock.badge.plus")
                }
                .disabled(!isOnline || !state.canCreate)

            case .retrieve:
                TextField("Vault code", text: $state.code)
                    .autocorrectionDisabled()

                SecureField("Vault password", text: $state.password)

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

// MARK: - Sheets

private struct VaultCodeSheet: View {
    let code: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("Enter this code and your vault password on the other device.")
                    .font(.callout)

                Text(code)
                    .font(.system(.footnote, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack {
                    ShareLink(item: code) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                    Spacer()
                }
            }
            .padding()
            .navigationTitle("Vault Code")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .frame(minWidth: 360, minHeight: 220)
    }
}

private struct VaultChangePasswordForm: View {
    @Bindable var state: VaultSetupState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                SecureField("New password", text: $state.newPassword)
                SecureField("Confirm new password", text: $state.confirmNewPassword)

                if let message = state.errorMessage {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                Button {
                    Task {
                        if await state.changePassword() {
                            dismiss()
                        }
                    }
                } label: {
                    Label("Change Password", systemImage: "key")
                }
                .disabled(!state.canChangePassword)
            }
            .navigationTitle("Change Vault Password")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .frame(minWidth: 340, minHeight: 240)
    }
}
