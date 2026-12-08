//
//  VaultSecretsStoreProtocol.swift
//  bbticker
//
//  Created by Aleh Fiodarau on 12/7/26.
//

import Foundation
import Security

protocol VaultSecretsStoreProtocol: Sendable {
    func load() throws -> VaultSecrets?
    func save(_ secrets: VaultSecrets) throws
    func delete() throws
}

enum VaultSecretsStoreError: Error, Equatable {
    case keychain(OSStatus)
    case corruptData
}

/// One vault per device for v1. Multi-vault later would key the item by vault id.
struct KeychainVaultSecretsStore: VaultSecretsStoreProtocol {
    private static let service = getBundleIdentifier() + ".vault"
    private static let account = "vault-secrets-v1"

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: Self.account,
            // Explicit: never rely on iCloud Keychain, even if it becomes available.
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any
        ]
    }

    func load() throws -> VaultSecrets? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)

        switch status {
        case errSecSuccess:
            guard let data = item as? Data else {
                throw VaultSecretsStoreError.corruptData
            }
            do {
                let secrets = try JSONDecoder().decode(VaultSecrets.self, from: data)
                try secrets.validate()
                return secrets
            } catch {
                throw VaultSecretsStoreError.corruptData
            }
        case errSecItemNotFound:
            return nil
        default:
            throw VaultSecretsStoreError.keychain(status)
        }
    }

    func save(_ secrets: VaultSecrets) throws {
        try secrets.validate()
        let data = try JSONEncoder().encode(secrets)

        let updateAttributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, updateAttributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }
        guard updateStatus == errSecItemNotFound else {
            throw VaultSecretsStoreError.keychain(updateStatus)
        }

        var addQuery = baseQuery
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw VaultSecretsStoreError.keychain(addStatus)
        }
    }

    func delete() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw VaultSecretsStoreError.keychain(status)
        }
    }
}
