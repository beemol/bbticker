import Foundation
import Observation

/// Backing state for `VaultStatusSection`. Owns the password/code fields and
/// the async vault actions; the view only presents it.
@MainActor
@Observable
final class VaultSetupState {
    enum Mode: String, CaseIterable, Identifiable {
        case create
        case retrieve

        var id: Self { self }

        var title: String {
            switch self {
            case .create: "Create"
            case .retrieve: "Retrieve"
            }
        }
    }

    var mode: Mode = .create
    var createCode = ""
    var password = ""
    var confirmPassword = ""
    var code = ""
    var newPassword = ""
    var confirmNewPassword = ""

    private(set) var isBusy = false
    private(set) var errorMessage: String?
    private(set) var vaultCode: String?

    private let vault: (any VaultManaging)?
    private let accounts: [String]
    private let endpoint: URL

    init(
        vault: (any VaultManaging)?,
        accounts: [String],
        endpoint: URL = VaultConfig.baseURL
    ) {
        self.vault = vault
        self.accounts = accounts
        self.endpoint = endpoint
    }

    // MARK: - Validation

    var canCreate: Bool {
        !isBusy
            && VaultCode.normalized(createCode) != nil
            && !password.isEmpty
            && password == confirmPassword
    }

    var canRetrieve: Bool {
        !isBusy
            && !password.isEmpty
            && !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var canChangePassword: Bool {
        !isBusy && !newPassword.isEmpty && newPassword == confirmNewPassword
    }

    // MARK: - Actions

    @discardableResult
    func create() async -> Bool {
        guard let vault else { return false }
        begin()
        defer { isBusy = false }

        do {
            try await vault.createVault(
                endpoint: endpoint,
                password: password,
                code: createCode,
                accounts: accounts
            )
            clearSecrets()
            return true
        } catch {
            errorMessage = VaultManager.userMessage(for: error)
            return false
        }
    }

    @discardableResult
    func retrieve() async -> Bool {
        guard let vault else { return false }
        begin()
        defer { isBusy = false }

        do {
            try await vault.retrieveVault(code: code, password: password)
            clearSecrets()
            return true
        } catch {
            errorMessage = VaultManager.userMessage(for: error)
            return false
        }
    }

    @discardableResult
    func loadCode() async -> Bool {
        guard let vault else { return false }
        begin()
        defer { isBusy = false }

        do {
            vaultCode = try await vault.makeVaultCode()
            return true
        } catch {
            errorMessage = VaultManager.userMessage(for: error)
            return false
        }
    }

    @discardableResult
    func changePassword() async -> Bool {
        guard let vault else { return false }
        begin()
        defer { isBusy = false }

        do {
            try await vault.changePassword(newPassword)
            newPassword = ""
            confirmNewPassword = ""
            return true
        } catch {
            errorMessage = VaultManager.userMessage(for: error)
            return false
        }
    }

    @discardableResult
    func reset() async -> Bool {
        guard let vault else { return false }
        begin()
        defer { isBusy = false }

        do {
            try await vault.reset()
            vaultCode = nil
            clearSecrets()
            return true
        } catch {
            errorMessage = VaultManager.userMessage(for: error)
            return false
        }
    }

    func clearError() {
        errorMessage = nil
    }

    // MARK: - Helpers

    private func begin() {
        isBusy = true
        errorMessage = nil
    }

    private func clearSecrets() {
        createCode = ""
        password = ""
        confirmPassword = ""
        code = ""
        newPassword = ""
        confirmNewPassword = ""
    }
}
