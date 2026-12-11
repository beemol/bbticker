import Testing
import Foundation
import LLCore
import LLDomain
@testable import bbticker

@Suite("Vault flow with mocked data")
struct VaultFlowTests {
    private let endpoint = URL(string: "https://vault.test.invalid")!

    @Test("A second device retrieves the vault and its credentials")
    func retrieveOnSecondDevice() async throws {
        let server = InMemoryVaultServer()
        let deviceA = VaultTestDevice(server: server)
        let deviceB = VaultTestDevice(server: server)

        let credentials = Credentials(
            apiKey: "key-A",
            apiSecret: "secret-A",
            passphrase: "pass-A"
        )
        await deviceA.credentials.seed(credentials, forAccount: "bybit")

        try await deviceA.manager.createVault(
            endpoint: endpoint,
            password: "correct horse battery",
            code: "k7q29xz4m3pb",
            accounts: ["bybit"]
        )
        let configuredA = await deviceA.manager.isConfigured()
        #expect(configuredA)

        let code = try await deviceA.manager.makeVaultCode()
        #expect(code == "k7q29xz4m3pb")
        try await deviceB.manager.retrieveVault(code: code, password: "correct horse battery")

        let configuredB = await deviceB.manager.isConfigured()
        #expect(configuredB)

        let pulled = try await deviceB.credentials.getCredentials(forAccount: "bybit")
        #expect(pulled == credentials)
    }

    @Test("A wrong password is rejected and stores nothing")
    func wrongPasswordRejected() async throws {
        let server = InMemoryVaultServer()
        let deviceA = VaultTestDevice(server: server)
        let deviceB = VaultTestDevice(server: server)

        await deviceA.credentials.seed(
            Credentials(apiKey: "k", apiSecret: "s"),
            forAccount: "bybit"
        )
        try await deviceA.manager.createVault(endpoint: endpoint, password: "right", code: "k7q29xz4m3pb", accounts: ["bybit"])
        let code = try await deviceA.manager.makeVaultCode()

        do {
            try await deviceB.manager.retrieveVault(code: code, password: "wrong")
            Issue.record("Expected retrieval to fail")
        } catch let error as VaultManagerError {
            #expect(error == .invalidPassword)
        }

        let configured = await deviceB.manager.isConfigured()
        #expect(!configured)
        let stored = try deviceB.secretsStore.load()
        #expect(stored == nil)
    }

    @Test("Changing the password replaces the recovery bundle")
    func changePassword() async throws {
        let server = InMemoryVaultServer()
        let deviceA = VaultTestDevice(server: server)
        let deviceB = VaultTestDevice(server: server)

        await deviceA.credentials.seed(
            Credentials(apiKey: "k", apiSecret: "s"),
            forAccount: "bybit"
        )
        try await deviceA.manager.createVault(endpoint: endpoint, password: "old", code: "k7q29xz4m3pb", accounts: ["bybit"])
        let code = try await deviceA.manager.makeVaultCode()

        try await deviceA.manager.changePassword("new")

        do {
            try await deviceB.manager.retrieveVault(code: code, password: "old")
            Issue.record("Old password should be rejected")
        } catch let error as VaultManagerError {
            #expect(error == .invalidPassword)
        }

        try await deviceB.manager.retrieveVault(code: code, password: "new")
        let pulled = try await deviceB.credentials.getCredentials(forAccount: "bybit")
        #expect(pulled.apiKey == "k")
    }
}

/// One simulated device: its own vault secrets, sync state, and credentials,
/// all sharing one in-memory server.
private struct VaultTestDevice: Sendable {
    let manager: VaultManager
    let credentials: InMemoryCredentialManager
    let secretsStore: InMemoryVaultSecretsStore
    let stateStore: InMemoryVaultSyncStateStore

    init(server: InMemoryVaultServer) {
        let credentials = InMemoryCredentialManager()
        let secretsStore = InMemoryVaultSecretsStore()
        let stateStore = InMemoryVaultSyncStateStore()

        self.credentials = credentials
        self.secretsStore = secretsStore
        self.stateStore = stateStore
        self.manager = VaultManager(
            secretsStore: secretsStore,
            credentials: credentials,
            clientFactory: { server.client(for: $0) },
            stateStoreFactory: { _ in stateStore }
        )
    }
}
