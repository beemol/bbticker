//
//  VaultManager.swift
//  bbticker
//
//  Created by Aleh Fiodarau on 12/9/26.
//
//  Owns vault lifecycle and a deliberately simple sync model:
//  - one sync task at a time;
//  - pressing Sync starts it, pressing again cancels it;
//  - the result is reported once when the task ends;
//  - no queue, no retry, no offline mode.
//

import Foundation
import CryptoKit
import LLApiService
import LLCore
import LLDomain

enum VaultManagerError: Error, Equatable {
    case alreadyConfigured
    case notConfigured
    case invalidCode
    case vaultMismatch
    case passwordRequired
    case invalidPassword
    case recoveryUnavailable
    case codeTaken
}

protocol VaultManaging: Sendable {
    func isConfigured() async -> Bool

    /// Creates a new vault with a user-supplied code and uploads the password-wrapped recovery bundle.
    func createVault(endpoint: URL, password: String, code: String, accounts: [String]) async throws
    /// Restores an existing vault on a new device from a vault code + password.
    func retrieveVault(code: String, password: String) async throws
    /// Re-wraps the recovery bundle with a new password.
    func changePassword(_ password: String) async throws
    /// Short non-secret code to enter on another device.
    func makeVaultCode() async throws -> String

    // Legacy MVK-in-code pairing, kept until the UI is fully on Option B.
    func join(invitation: String) async throws
    func makeInvitation() async throws -> String

    func refreshStatus() async
    /// Starts a sync, or cancels the one in progress.
    func syncNow() async

    func reset() async throws
    func credentialSaved(account: String)
    func credentialDeleted(account: String)
}

actor VaultManager: VaultManaging {
    typealias ClientFactory = (VaultConnection) -> any VaultAPIClientProtocol
    typealias StateStoreFactory = (UUID) -> any VaultSyncStateStoreProtocol

    private let secretsStore: any VaultSecretsStoreProtocol
    private let credentials: any CredentialManagerProtocol
    private let clientFactory: ClientFactory
    private let stateStoreFactory: StateStoreFactory
    private let logger: LogsProtocol?
    private let analytics: (any AnalyticsManagerProtocol)?
    private let statusReporter: (any VaultStatusReporting)?

    private var secrets: VaultSecrets?
    private var sync: VaultSyncService?
    private var syncTask: Task<Void, Never>?

    init(
        secretsStore: any VaultSecretsStoreProtocol,
        credentials: any CredentialManagerProtocol,
        urlSession: URLSessionProtocol = URLSession.shared,
        logger: LogsProtocol? = nil,
        analytics: (any AnalyticsManagerProtocol)? = nil,
        statusReporter: (any VaultStatusReporting)? = nil,
        clientFactory: ClientFactory? = nil,
        stateStoreFactory: StateStoreFactory? = nil
    ) {
        self.secretsStore = secretsStore
        self.credentials = credentials
        self.logger = logger
        self.analytics = analytics
        self.statusReporter = statusReporter
        self.clientFactory = clientFactory ?? { connection in
            VaultAPIClient(connection: connection, urlSession: urlSession, logger: logger, analytics: analytics)
        }
        self.stateStoreFactory = stateStoreFactory ?? { vaultId in
            UserDefaultsVaultSyncStateStore(vaultId: vaultId)
        }
    }

    // MARK: - Lifecycle

    func isConfigured() async -> Bool {
        currentSecrets() != nil
    }

    func createVault(endpoint: URL, password: String, code: String, accounts: [String]) async throws {
        guard currentSecrets() == nil else { throw VaultManagerError.alreadyConfigured }
        guard !password.isEmpty else { throw VaultManagerError.passwordRequired }
        guard let vaultCode = VaultCode.normalized(code) else {
            throw VaultManagerError.invalidCode
        }

        await report(.syncing)
        do {
            let masterKey = VaultCrypto.generateMasterKey()
            let newSecrets = VaultSecrets(
                vaultId: VaultCode.vaultId(from: vaultCode),
                vaultCode: vaultCode,
                masterKey: masterKey.withUnsafeBytes { Data($0) },
                authKey: VaultCrypto.generateAuthKey(),
                endpoint: endpoint
            )
            try newSecrets.validate()

            // Server first: a failed request leaves no local half-configuration.
            let client = clientFactory(newSecrets.connection)
            do {
                _ = try await client.createVault()
            } catch let error as VaultTransportError {
                switch error {
                case .rejected, .conflict:
                    throw VaultManagerError.codeTaken
                default:
                    throw error
                }
            }

            // Password-wrapped keys so a second device can retrieve the vault.
            let bundle = try VaultRecoveryCrypto().makeBundle(secrets: newSecrets, password: password)
            try await client.putRecoveryBundle(bundle)

            try secretsStore.save(newSecrets)

            self.secrets = newSecrets
            self.sync = try VaultSyncService(
                secrets: newSecrets,
                client: client,
                stateStore: stateStoreFactory(newSecrets.vaultId),
                credentials: credentials
            )

            for account in accounts {
                try await push(account: account)
            }

            await report(.synced(lastSyncedAt: nil))
        } catch {
            await report(.failed(message: Self.userMessage(for: error)))
            throw error
        }
    }

    func retrieveVault(code: String, password: String) async throws {
        guard currentSecrets() == nil else { throw VaultManagerError.alreadyConfigured }
        guard !password.isEmpty else { throw VaultManagerError.passwordRequired }

        await report(.syncing)
        do {
            guard let normalizedCode = VaultCode.normalized(code) else {
                throw VaultManagerError.invalidCode
            }
            let vaultId = VaultCode.vaultId(from: normalizedCode)

            // The device has no auth key yet: the recovery GET is unauthenticated.
            let connection = VaultConnection(
                baseURL: VaultConfig.baseURL,
                vaultId: vaultId,
                authKey: ""
            )
            let anonymousClient = clientFactory(connection)
            let bundle = try await anonymousClient.getRecoveryBundle()
            guard bundle.vaultId == vaultId else {
                throw VaultManagerError.vaultMismatch
            }

            let recovered: VaultSecrets
            do {
                recovered = try VaultRecoveryCrypto().unlock(bundle: bundle, password: password)
            } catch let error as VaultRecoveryCryptoError {
                switch error {
                case .invalidPassword:
                    throw VaultManagerError.invalidPassword
                default:
                    throw VaultManagerError.recoveryUnavailable
                }
            }

            // Verify access (and fetch records) before persisting anything locally.
            let service = try VaultSyncService(
                secrets: recovered,
                client: clientFactory(recovered.connection),
                stateStore: stateStoreFactory(recovered.vaultId),
                credentials: credentials
            )
            _ = try await service.pull()

            try secretsStore.save(recovered)
            self.secrets = recovered
            self.sync = service
            await report(.synced(lastSyncedAt: .now))
        } catch {
            await report(.failed(message: Self.userMessage(for: error)))
            throw error
        }
    }

    func changePassword(_ password: String) async throws {
        guard let secrets = currentSecrets() else { throw VaultManagerError.notConfigured }
        guard !password.isEmpty else { throw VaultManagerError.passwordRequired }

        do {
            let bundle = try VaultRecoveryCrypto().makeBundle(secrets: secrets, password: password)
            try await clientFactory(secrets.connection).putRecoveryBundle(bundle)
        } catch {
            await report(.failed(message: Self.userMessage(for: error)))
            throw error
        }
    }

    func makeVaultCode() async throws -> String {
        guard let secrets = currentSecrets() else { throw VaultManagerError.notConfigured }
        return secrets.vaultCode
    }

    func join(invitation: String) async throws {
        guard currentSecrets() == nil else { throw VaultManagerError.alreadyConfigured }

        await report(.syncing)
        do {
            let accepted = try await SharedSecretInvitationAccepter().accept(invitation: invitation)
            let service = try VaultSyncService(
                secrets: accepted,
                client: clientFactory(accepted.connection),
                stateStore: stateStoreFactory(accepted.vaultId),
                credentials: credentials
            )

            // Verify access before persisting: a bad code must not poison the Keychain.
            _ = try await service.pull()
            try secretsStore.save(accepted)

            self.secrets = accepted
            self.sync = service
            await report(.synced(lastSyncedAt: .now))
        } catch {
            await report(.failed(message: Self.userMessage(for: error)))
            throw error
        }
    }

    func makeInvitation() async throws -> String {
        guard let secrets = currentSecrets() else { throw VaultManagerError.notConfigured }
        return try await SharedSecretInvitationProvider(secrets: secrets).makeInvitation()
    }

    func reset() async throws {
        syncTask?.cancel()
        syncTask = nil

        if let secrets {
            stateStoreFactory(secrets.vaultId).delete()
        }
        try secretsStore.delete()

        secrets = nil
        sync = nil

        await report(.notConfigured)
    }

    // MARK: - Status

    func refreshStatus() async {
        guard currentSecrets() != nil else {
            await report(.notConfigured)
            return
        }
        await report(.synced(lastSyncedAt: nil))
    }

    // MARK: - Sync

    func syncNow() async {
        // Second press = cancel. The running task reports its final state.
        if let task = syncTask {
            task.cancel()
            return
        }

        guard currentSecrets() != nil else {
            await report(.notConfigured)
            return
        }

        await report(.syncing)
        let task = Task { await self.performPull() }
        syncTask = task
        await task.value
    }

    private func performPull() async {
        do {
            let service = try getSyncService()
            _ = try await service.pull()
            await report(.synced(lastSyncedAt: .now))
        } catch {
            if Task.isCancelled {
                await report(.synced(lastSyncedAt: nil))
            } else {
                logger?.log(
                    type: .error,
                    message: "Vault sync failed: \(String(describing: error))",
                    category: .api
                )
                await report(.failed(message: Self.userMessage(for: error)))
            }
        }

        syncTask = nil
    }

    // MARK: - Changed credentials

    /// Fire-and-forget: save/delete already happened locally; upload it once.
    /// No queue: if this fails, the UI reports the failure and the user can save again.
    nonisolated func credentialSaved(account: String) {
        Task { await self.uploadSaved(account: account) }
    }

    nonisolated func credentialDeleted(account: String) {
        Task { await self.uploadDeleted(account: account) }
    }

    private func uploadSaved(account: String) async {
        guard currentSecrets() != nil else { return }
        do {
            try await push(account: account)
        } catch {
            await report(.failed(message: Self.userMessage(for: error)))
        }
    }

    private func uploadDeleted(account: String) async {
        guard currentSecrets() != nil else { return }
        do {
            let service = try getSyncService()
            try await service.delete(account: account)
        } catch {
            await report(.failed(message: Self.userMessage(for: error)))
        }
    }

    private func push(account: String) async throws {
        let service = try getSyncService()
        try await service.push(account: account)
    }

    // MARK: - Internals

    private func report(_ status: VaultSyncStatus) async {
        guard let statusReporter else { return }
        await statusReporter.report(status)
    }

    private func currentSecrets() -> VaultSecrets? {
        if let secrets { return secrets }
        let loaded = try? secretsStore.load()
        secrets = loaded
        return loaded
    }

    private func getSyncService() throws -> VaultSyncService {
        if let sync { return sync }
        guard let secrets = currentSecrets() else {
            throw VaultManagerError.notConfigured
        }
        let service = try VaultSyncService(
            secrets: secrets,
            client: clientFactory(secrets.connection),
            stateStore: stateStoreFactory(secrets.vaultId),
            credentials: credentials
        )
        sync = service
        return service
    }

    static func userMessage(for error: Error) -> String {
        if let manager = error as? VaultManagerError {
            switch manager {
            case .invalidCode:
                return "Invalid vault code."
            case .vaultMismatch:
                return "Vault code doesn't match the vault on the server."
            case .passwordRequired:
                return "Enter a vault password."
            case .invalidPassword:
                return "Wrong password."
            case .recoveryUnavailable:
                return "This vault can't be opened. Recovery data is damaged."
            case .codeTaken:
                return "That vault code is already in use. Choose another."
            case .alreadyConfigured:
                return "A vault is already configured."
            case .notConfigured:
                return "Vault is not configured."
            }
        }

        if let recovery = error as? VaultRecoveryCryptoError {
            switch recovery {
            case .invalidPassword:
                return "Wrong password."
            case .unsupportedKDF, .invalidBundle, .keyDerivationFailed,
                 .randomGenerationFailed, .invalidPayload:
                return "This vault can't be opened."
            }
        }

        if let transport = error as? VaultTransportError {
            switch transport {
            case .unauthorized:
                return "Vault access denied. Re-pair this device."
            case .notFound:
                return "Vault not found on the server."
            case .server:
                return "Sync server unavailable."
            case .badURL, .invalidResponse, .decodingFailed, .conflict,
                 .payloadTooLarge, .rejected, .unsupportedSchema:
                return "Sync failed."
            }
        }

        if let sync = error as? VaultSyncError {
            switch sync {
            case .unsupportedKeyVersion:
                return "Vault key changed on another device. Re-pair required."
            default:
                return "Sync failed."
            }
        }

        if error is URLError {
            return "No connection."
        }
        return "Sync failed."
    }
}
