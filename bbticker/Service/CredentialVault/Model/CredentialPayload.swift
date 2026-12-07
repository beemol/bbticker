//
//  CredentialPayload.swift
//  bbticker
//
//  Created by Aleh Fiodarau on 12/7/26.
//

import Foundation
import LLCore

struct CredentialPayload: Codable, Sendable, Equatable {
    /// Bump if the payload shape changes incompatibly.
    let payloadSchemaVersion: Int

    let apiKey: String
    let apiSecret: String
    let passphrase: String        // "" means none (canonical form)

    // metadata
    let exchangeCreatedAt: Date?
    let exchangeExpiredAt: Date?
    let savedAt: Date
    let lastVerifiedAt: Date?
    let sourceDeviceId: String?
}

extension CredentialPayload {
    static let currentPayloadSchemaVersion = 1

    init(
        credentials: Credentials,
        exchangeCreatedAt: Date? = nil,
        exchangeExpiredAt: Date? = nil,
        savedAt: Date = .now,
        lastVerifiedAt: Date? = nil,
        sourceDeviceId: String? = nil
    ) {
        self.payloadSchemaVersion = Self.currentPayloadSchemaVersion
        self.apiKey = credentials.apiKey
        self.apiSecret = credentials.apiSecret
        self.passphrase = credentials.passphrase ?? ""
        self.exchangeCreatedAt = exchangeCreatedAt
        self.exchangeExpiredAt = exchangeExpiredAt
        self.savedAt = savedAt
        self.lastVerifiedAt = lastVerifiedAt
        self.sourceDeviceId = sourceDeviceId
    }

    var credentials: Credentials {
        Credentials(
            apiKey: apiKey,
            apiSecret: apiSecret,
            passphrase: passphrase.isEmpty ? nil : passphrase
        )
    }
}
