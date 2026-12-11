//
//  VaultPairingInvitation.swift
//  bbticker
//
//  Created by Aleh Fiodarau on 12/8/26.
//

import Foundation

struct VaultPairingInvitation: Codable, Sendable, Equatable {
    static let currentVersion = 2

    let version: Int
    let vaultId: UUID
    let vaultCode: String
    let keyVersion: Int
    let masterKey: Data        // base64 in JSON
    let authKey: String
    let endpoint: URL
    let createdAt: Date
    let expiresAt: Date
}

extension VaultPairingInvitation {
    init(secrets: VaultSecrets, ttl: TimeInterval = 120) {
        self.version = Self.currentVersion
        self.vaultId = secrets.vaultId
        self.vaultCode = secrets.vaultCode
        self.keyVersion = secrets.keyVersion
        self.masterKey = secrets.masterKey
        self.authKey = secrets.authKey
        self.endpoint = secrets.endpoint
        self.createdAt = .now
        self.expiresAt = Date.now.addingTimeInterval(ttl)
    }

    func makeSecrets() throws -> VaultSecrets {
        guard version == Self.currentVersion else {
            throw VaultPairingError.unsupportedVersion(version)
        }
        guard expiresAt > .now else {
            throw VaultPairingError.expired
        }
        let secrets = VaultSecrets(
            vaultId: vaultId,
            vaultCode: vaultCode,
            keyVersion: keyVersion,
            masterKey: masterKey,
            authKey: authKey,
            endpoint: endpoint,
            createdAt: createdAt
        )
        do {
            try secrets.validate()
        } catch {
            throw VaultPairingError.invalidSecrets
        }
        return secrets
    }
}
