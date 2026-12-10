//
//  InMemoryCredentialManager.swift
//  bbticker
//
//  Mock CredentialManagerProtocol that actually stores credentials in memory.
//  Use it to run the vault flow without the Keychain (tests, previews, or a
//  temporary app-wiring swap).
//

import Foundation
import Security
import LLCore
import LLDomain

enum InMemoryCredentialManagerError: Error, Equatable {
    case missing(String)
}

actor InMemoryCredentialManager: CredentialManagerProtocol {
    private var store: [String: Credentials] = [:]

    /// Pre-populate credentials before creating a vault.
    func seed(_ credentials: Credentials, forAccount account: String) {
        store[account] = credentials
    }

    func getCredentials(forAccount account: String) async throws -> Credentials {
        guard let credentials = store[account] else {
            throw InMemoryCredentialManagerError.missing(account)
        }
        return credentials
    }

    func saveCredentials(
        key: String,
        secret: String,
        passphrase: String,
        forAccount account: String
    ) async -> CredentialsSaveResult {
        store[account] = Credentials(
            apiKey: key,
            apiSecret: secret,
            passphrase: passphrase.isEmpty ? nil : passphrase
        )
        return .changed
    }

    func deleteCredentials(forAccount account: String) async -> OSStatus {
        store.removeValue(forKey: account) == nil ? errSecItemNotFound : errSecSuccess
    }
}
