//
//  VaultSecrets.swift
//  bbticker
//
//  Created by Aleh Fiodarau on 12/7/26.
//

import Foundation
import CryptoKit
import LLDomain

enum VaultSecretsError: Error, Equatable {
    case unsupportedFormat(Int)
    case invalidVaultCode
    case invalidMasterKey
    case invalidAuthKey
    case invalidKeyVersion
}

/// Everything needed to talk to and decrypt a vault. Stored in the Keychain
struct VaultSecrets: Codable, Sendable, Equatable {
    static let currentFormatVersion = 2

    let formatVersion: Int
    let vaultId: UUID
    let vaultCode: String
    let keyVersion: Int
    /// 32 raw bytes. This is the MVK — the key that actually seals credentials.
    let masterKey: Data
    /// base64url of 32 bytes. Bearer token for the server; cannot decrypt anything.
    let authKey: String
    let endpoint: URL
    let createdAt: Date

    init(
        vaultId: UUID,
        vaultCode: String,
        keyVersion: Int = 1,
        masterKey: Data,
        authKey: String,
        endpoint: URL,
        createdAt: Date = .now
    ) {
        self.formatVersion = Self.currentFormatVersion
        self.vaultId = vaultId
        self.vaultCode = vaultCode
        self.keyVersion = keyVersion
        self.masterKey = masterKey
        self.authKey = authKey
        self.endpoint = endpoint
        self.createdAt = createdAt
    }

    func validate() throws {
        guard formatVersion == Self.currentFormatVersion else {
            throw VaultSecretsError.unsupportedFormat(formatVersion)
        }
        guard VaultCode.normalized(vaultCode) != nil else {
            throw VaultSecretsError.invalidVaultCode
        }
        guard masterKey.count == 32 else {
            throw VaultSecretsError.invalidMasterKey
        }
        guard let authBytes = Base64URL.decode(authKey), authBytes.count == 32 else {
            throw VaultSecretsError.invalidAuthKey
        }
        guard keyVersion >= 1 else {
            throw VaultSecretsError.invalidKeyVersion
        }
    }

    func makeCrypto() throws -> VaultCrypto {
        try validate()
        let key = SymmetricKey(data: masterKey)
        return try VaultCrypto(masterKey: key, vaultId: vaultId, keyVersion: keyVersion)
    }
}
