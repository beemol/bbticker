import Testing
import Foundation
import LLCore
import LLDomain
@testable import bbticker

@Suite("Vault flow with mocked data")
struct VaultFlowTests {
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

        try await deviceA.manager.createVault(code: "k7q29xz4m3pb", accounts: ["bybit"])
        let configuredA = await deviceA.manager.isConfigured()
        #expect(configuredA)

        let code = try await deviceA.manager.makeVaultCode()
        #expect(code == "k7q29xz4m3pb")
        try await deviceB.manager.retrieveVault(code: code)

        let configuredB = await deviceB.manager.isConfigured()
        #expect(configuredB)

        let pulled = try await deviceB.credentials.getCredentials(forAccount: "bybit")
        #expect(pulled == credentials)
    }

    @Test("A different code finds no vault and stores nothing")
    func wrongCodeRejected() async throws {
        let server = InMemoryVaultServer()
        let deviceA = VaultTestDevice(server: server)
        let deviceB = VaultTestDevice(server: server)

        await deviceA.credentials.seed(
            Credentials(apiKey: "k", apiSecret: "s"),
            forAccount: "bybit"
        )
        try await deviceA.manager.createVault(code: "k7q29xz4m3pb", accounts: ["bybit"])

        do {
            try await deviceB.manager.retrieveVault(code: "wrongcode123")
            Issue.record("Expected retrieval to fail")
        } catch let error as VaultTransportError {
            #expect(error == .notFound)
        }

        let configured = await deviceB.manager.isConfigured()
        #expect(!configured)
        let stored = try deviceB.secretsStore.load()
        #expect(stored == nil)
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
