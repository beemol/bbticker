//
//  VaultPairingCodec.swift
//  bbticker
//
//  Created by Aleh Fiodarau on 12/8/26.
//

import Foundation
import LLDomain

// Encode invitation as versioned text so the QR format can evolve independently of VaultSecrets’ storage format
enum VaultPairingCodec {
    static let prefix = "bbticker-pair:v1:"

    static func encode(_ invitation: VaultPairingInvitation) throws -> String {
        let data = try JSONEncoder().encode(invitation)
        return prefix + Base64URL.encode(data)
    }

    static func decode(_ string: String) throws -> VaultPairingInvitation {
        guard string.hasPrefix(prefix),
              let data = Base64URL.decode(String(string.dropFirst(prefix.count)))
        else {
            throw VaultPairingError.malformed
        }
        do {
            return try JSONDecoder().decode(VaultPairingInvitation.self, from: data)
        } catch {
            throw VaultPairingError.malformed
        }
    }
}
