//
//  VaultInvitation.swift
//  bbticker
//
//  Created by Aleh Fiodarau on 12/8/26.
//

// a small module that produces/consumes VaultSecrets, behind protocol for extendability

enum VaultPairingError: Error, Equatable {
    case malformed
    case unsupportedVersion(Int)
    case expired
    case invalidSecrets
}

/// Device that already has the vault.
protocol VaultInvitationProviding: Sendable {
    func makeInvitation() async throws -> String
}

/// Device that wants the vault.
protocol VaultInvitationAccepting: Sendable {
    func accept(invitation: String) async throws -> VaultSecrets
}
