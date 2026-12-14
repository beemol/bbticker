//
//  WalletRepositoryProtocol.swift
//  bbticker
//
//  Created by Aleh Fiodarau on 28/05/2026.
//

import Foundation
import LLCore
import LLDomain

protocol WalletRepositoryProtocol: Sendable {
    func getWalletData(for exchange: Exchange) async throws -> WalletData
    func getApiKeyInfo(for exchange: Exchange) async throws -> ApiKeyInfo
}

@MainActor
final class WalletRepository: WalletRepositoryProtocol {
    
    private let credentialManager: CredentialManagerProtocol
    private let apiService: APIServiceProtocol
    
    init(credentialManager: CredentialManagerProtocol,
         apiService: APIServiceProtocol) {
        self.credentialManager = credentialManager
        self.apiService = apiService
    }
    
    func getWalletData(for exchange: Exchange) async throws -> WalletData {
        let credentials = try await credentialManager.getCredentials(forAccount: exchange.envIDString)
        
        if credentials.apiKey.isEmpty || credentials.apiSecret.isEmpty {
            throw APIDomainError.missingOrInvalidParams(context: APIErrorContext(exchange: exchange.identifier))
        }
        
        return try await apiService.fetchWalletBalance(for: exchange)
    }
    
    func getApiKeyInfo(for exchange: Exchange) async throws -> ApiKeyInfo {
        let credentials = try await credentialManager.getCredentials(forAccount: exchange.envIDString)
        
        if credentials.apiKey.isEmpty || credentials.apiSecret.isEmpty {
            throw APIDomainError.missingOrInvalidParams(context: APIErrorContext(exchange: exchange.identifier))
        }

        // Not every exchange exposes a key-info route (PrimeXBT has none), so
        // there is no expiry to query. Report the key as active instead of
        // issuing a request that cannot be built.
        let supportsKeyInfo = apiService.registry
            .capabilities(for: exchange.identifier)?
            .endpoints[.apiKeyInfo] != nil
        guard supportsKeyInfo else {
            return ApiKeyInfoData(createdAt: Date())
        }
        
        let data = try await apiService.fetchApiKeyInfo(for: exchange)
        return data
    }
}
