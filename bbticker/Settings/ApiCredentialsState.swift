//
//  ApiCredentialsState.swift
//  bbticker
//
//  Created by Aleh Fiodarau on 17/11/2025.
//

import SwiftUI
import Observation
import LLCore
import LLDomain

enum SaveStatus: Equatable {
    case idle
    case success(message: String)
    case failure(message: String)

    var message: String {
        switch self {
        case .idle: return ""
        case .success(let msg): return msg
        case .failure(let msg): return msg
        }
    }

    var isShowing: Bool {
        if case .idle = self { return false }
        return true
    }
}

@MainActor
@Observable
final class ApiCredentialsState {
    var apiKey: String = ""
    var apiSecret: String = ""
    var apiPassphrase: String = ""
    var isSecureField: Bool = true
    var saveStatus: SaveStatus = .idle
    
    let settingsService: any SettingsServiceProtocol
    let credentialManager: CredentialManagerProtocol
    let vault: (any VaultManaging)?
    
    init(settingsService: any SettingsServiceProtocol,
         credentialManager: CredentialManagerProtocol,
         vault: (any VaultManaging)? = nil) {

        self.settingsService = settingsService
        self.credentialManager = credentialManager
        self.vault = vault
    }
    
    var canSaveCredentials: Bool {
        let hasKeyAndSecret = !apiKey.isEmpty && !apiSecret.isEmpty
        
        // KuCoin requires a passphrase, other exchanges don't
        if settingsService.state.exchange.identifier == .kucoin {
            return hasKeyAndSecret && !apiPassphrase.isEmpty
        }
        
        return hasKeyAndSecret
    }
    
    var requiresPassphrase: Bool {
        if settingsService.state.exchange.identifier == .kucoin {
            return true
        }
        return false
    }
    
    func saveCredentials() async {
        let account = settingsService.state.exchange.envIDString
        
        let status = await credentialManager.saveCredentials(
            key: apiKey,
            secret: apiSecret,
            passphrase: apiPassphrase,
            forAccount: account
        )
        
        if status == .changed {
            settingsService.credentialsChanged()
            saveStatus = .success(message: "Credentials saved successfully!")
            await AnalyticsManager.shared.track(.credentialsSaved)
            vault?.credentialSaved(account: account)   // fire-and-forget
        } else if case let .failed(errorStatus) = status {
            saveStatus = .failure(message: "Failed to save credentials (Error: \(errorStatus)).")
            await AnalyticsManager.shared.track(.keychainError(operation: "save", status: errorStatus))
        }
    }
    
    func deleteCredentials() async {
        let account = settingsService.state.exchange.envIDString
        
        let status = await credentialManager.deleteCredentials(
            forAccount: account
        )
        
        if status == errSecSuccess {
            settingsService.credentialsChanged()
            saveStatus = .success(message: "Credentials deleted!")
            clearFields()
            await AnalyticsManager.shared.track(.credentialsDeleted)
            vault?.credentialDeleted(account: account)  // fire-and-forget
        } else {
            saveStatus = .failure(message: "Failed to delete credentials (Error: \(status)).")
            await AnalyticsManager.shared.track(.keychainError(operation: "delete", status: status))
        }
    }
    
    func loadCredentials() async {
        let account = settingsService.state.exchange.envIDString
        
        if let credentials = try? await credentialManager.getCredentials(forAccount: account) {
            apiKey = credentials.apiKey
            apiSecret = credentials.apiSecret
            apiPassphrase = credentials.passphrase ?? ""
        } else {
            clearFields()
        }
    }
    
    func clearFields() {
        apiKey = ""
        apiSecret = ""
        apiPassphrase = ""
    }
    
    func toggleSecureField() {
        isSecureField.toggle()
    }
}
