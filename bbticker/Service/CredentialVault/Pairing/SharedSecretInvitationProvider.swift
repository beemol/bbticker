//
//  SharedSecretInvitationProvider.swift
//  bbticker
//
//  Created by Aleh Fiodarau on 12/8/26.
//

/*
 v1 pairing uses a shared-secret QR: the code contains the MVK and auth token.
 Anyone who obtains the code has full vault access. There is no device authentication.
 The code is single-purpose, expires quickly, and must never be shared, screenshotted, or logged.
 This is accepted for single-user v1 and will be replaced by public-key-based pairing later.
*/

struct SharedSecretInvitationProvider: VaultInvitationProviding {
    let secrets: VaultSecrets
    func makeInvitation() async throws -> String {
        try VaultPairingCodec.encode(VaultPairingInvitation(secrets: secrets))
    }
}

struct SharedSecretInvitationAccepter: VaultInvitationAccepting {
    func accept(invitation: String) async throws -> VaultSecrets {
        try VaultPairingCodec.decode(invitation).makeSecrets()
    }
}
