//
//  WalletRepositoryTests.swift
//  bbtickerTests
//
//  Created by Aleh Fiodarau on 29/05/2026.
//

import Testing
import LLCore
import LLDomain
import LLDomain
@testable import bbticker
import Foundation

@MainActor
struct WalletRepositoryTests {
    
    let walletRepository = MockWalletRepository()
    
    lazy var bbClient = BBClient(settingsService: MockSettingsService(),
                          networkMonitor: MockNetworkStore(),
                          sharedDataManager: MockSharedDataManager(),
                          walletRepository: walletRepository)

//    @Test mutating func testBBClientHandlesAllRepositoryErrors() async throws {
//        for repositoryError in WalletRepositoryError.allCases {
//            
//            walletRepository.errorToThrow = repositoryError
//            
//            await bbClient.connect()
//            
//            // Verify BBClient handles each error appropriately
//            switch repositoryError {
//            case .noCredentials:
//                #expect(bbClient.connectionStatus == .disconnected)
//                //#expect(bbClient.authenticationError == "Missing API credentials")
//            case .noData:
//                #expect(bbClient.connectionStatus == .disconnected)
//                //#expect(bbClient.authenticationError == "API key has expired")
//            }
//        }
//    }
}

class MockWalletRepository: WalletRepositoryProtocol, @unchecked Sendable {
    func getApiKeyInfo(for exchange: LLCore.Exchange) async throws -> any LLDomain.ApiKeyInfo {
        ApiKeyInfoData(createdAt: Date())
    }
    
    var errorToThrow: Error? = nil
    
    private let apiService: APIServiceProtocol?
    private let credentialsManager: CredentialManagerProtocol?
    
    init(apiService: APIServiceProtocol? = nil, credentialsManager: CredentialManagerProtocol? = nil) {
        self.apiService = apiService
        self.credentialsManager = credentialsManager
    }
    
    func getWalletData(for exchange: LLCore.Exchange) async throws -> WalletData {
        if let credentialsManager = credentialsManager {
            do {
                _ = try await credentialsManager.getCredentials(forAccount: exchange.envIDString)
            } catch {
                throw error
            }
        }
        
        if let error = errorToThrow {
            throw error
        } else if let api = apiService {
            return try await api.fetchWalletBalance(for: exchange)
        }
        
        return WalletData(totalEquity: 123.45, walletBalance: 54.321)
    }
}

// MARK: - Key-info route

@MainActor
struct KeyInfoRouteTests {

    final class StubAPIService: APIServiceProtocol {
        let registry: any ExchangeRegistryProtocol
        private(set) var apiKeyInfoCalls = 0

        init(registry: any ExchangeRegistryProtocol) {
            self.registry = registry
        }

        func fetchApiKeyInfo(for exchange: Exchange) async throws -> any ApiKeyInfo {
            apiKeyInfoCalls += 1
            return ApiKeyInfoData(deadlineDay: 15, createdAt: Date())
        }

        func fetchWalletBalance(for exchange: Exchange) async throws -> WalletData {
            fatalError("Not used in these tests")
        }

        func fetchWalletBalanceForCurrentExchange() async throws -> WalletData {
            fatalError("Not used in these tests")
        }
    }

    private func repository(
        for identifier: ExchangeIdentifier,
        signer: RequestSigner
    ) async -> (WalletRepository, StubAPIService) {
        let api = StubAPIService(registry: RegistryHelper().getRegistry(for: [identifier: signer]))
        let credentials = InMemoryCredentialManager()
        await credentials.seed(
            Credentials(apiKey: "key", apiSecret: "secret"),
            forAccount: Exchange(identifier, wallet: .unified).envIDString
        )
        return (WalletRepository(credentialManager: credentials, apiService: api), api)
    }

    @Test("PrimeXBT has no key-info route, so the request is skipped")
    func testPrimeXBTKeyInfoSkipped() async throws {
        let (repository, api) = await repository(for: .primexbtUSDC, signer: PrimeXBTSigner())
        let exchange = Exchange(.primexbtUSDC, wallet: .unified)

        let info = try await repository.getApiKeyInfo(for: exchange)

        #expect(info.deadlineDay == nil)
        #expect(info.expiredAt == nil)
        #expect(api.apiKeyInfoCalls == 0)
    }

    @Test("Exchanges with a key-info route still use it")
    func testBybitKeyInfoRequested() async throws {
        let (repository, api) = await repository(for: .bybit, signer: IOSSigner())
        let exchange = Exchange(.bybit, wallet: .unified)

        let info = try await repository.getApiKeyInfo(for: exchange)

        #expect(info.deadlineDay == 15)
        #expect(api.apiKeyInfoCalls == 1)
    }
}
