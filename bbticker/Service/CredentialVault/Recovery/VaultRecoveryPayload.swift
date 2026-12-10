//
//  VaultRecoveryPayload.swift
//  bbticker
//
//  Plaintext sealed inside VaultRecoveryBundle.sealed. Never sent or stored unsealed.
//

import Foundation

enum VaultRecoveryPayloadError: Error, Equatable {
    case unsupportedSchema(Int)
    case invalidSecrets
}

struct VaultRecoveryPayload: Codable, Sendable, Equatable {
    static let currentSchemaVersion = 1

    let schemaVersion: Int
    let vaultId: UUID
    let keyVersion: Int
    /// 32 raw bytes (MVK).
    let masterKey: Data
    /// base64url of 32 bytes.
    let authKey: String
    let endpoint: URL
    let createdAt: Date

    init(secrets: VaultSecrets) {
        self.schemaVersion = Self.currentSchemaVersion
        self.vaultId = secrets.vaultId
        self.keyVersion = secrets.keyVersion
        self.masterKey = secrets.masterKey
        self.authKey = secrets.authKey
        self.endpoint = secrets.endpoint
        self.createdAt = secrets.createdAt
    }

    func validate() throws {
        guard schemaVersion == Self.currentSchemaVersion else {
            throw VaultRecoveryPayloadError.unsupportedSchema(schemaVersion)
        }
        do {
            try makeSecrets().validate()
        } catch {
            throw VaultRecoveryPayloadError.invalidSecrets
        }
    }

    func makeSecrets() throws -> VaultSecrets {
        VaultSecrets(
            vaultId: vaultId,
            keyVersion: keyVersion,
            masterKey: masterKey,
            authKey: authKey,
            endpoint: endpoint,
            createdAt: createdAt
        )
    }
}
