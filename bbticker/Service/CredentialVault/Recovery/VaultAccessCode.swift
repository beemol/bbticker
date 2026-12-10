//
//  VaultAccessCode.swift
//  bbticker
//
//  Non-secret pointer to a vault: which vault it is and where it lives.
//  Carries no key material, so it is safe to show, copy, or share. The password
//  is what actually unlocks the vault (see VaultRecoveryCrypto).
//

import Foundation
import LLDomain

enum VaultAccessCodeError: Error, Equatable {
    case malformed
    case unsupportedVersion(Int)
    case invalidPayload
}

struct VaultAccessCode: Codable, Sendable, Equatable {
    static let currentVersion = 1

    let version: Int
    let vaultId: UUID
    let endpoint: URL

    init(vaultId: UUID, endpoint: URL) {
        self.version = Self.currentVersion
        self.vaultId = vaultId
        self.endpoint = endpoint
    }

    init(secrets: VaultSecrets) {
        self.init(vaultId: secrets.vaultId, endpoint: secrets.endpoint)
    }

    func validate() throws {
        guard version == Self.currentVersion else {
            throw VaultAccessCodeError.unsupportedVersion(version)
        }
        guard endpoint.scheme != nil, endpoint.host != nil else {
            throw VaultAccessCodeError.invalidPayload
        }
    }

    /// Connection for an unauthenticated client (recovery GET).
    func connection() -> VaultConnection {
        VaultConnection(baseURL: endpoint, vaultId: vaultId, authKey: "")
    }
}

enum VaultAccessCodeCodec {
    static let prefix = "bbticker-vault:v1:"

    static func encode(_ code: VaultAccessCode) throws -> String {
        let data = try JSONEncoder().encode(code)
        return prefix + Base64URL.encode(data)
    }

    static func decode(_ string: String) throws -> VaultAccessCode {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix(prefix),
              let data = Base64URL.decode(String(trimmed.dropFirst(prefix.count)))
        else {
            throw VaultAccessCodeError.malformed
        }

        do {
            let code = try JSONDecoder().decode(VaultAccessCode.self, from: data)
            try code.validate()
            return code
        } catch let error as VaultAccessCodeError {
            throw error
        } catch {
            throw VaultAccessCodeError.malformed
        }
    }
}
