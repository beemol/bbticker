//
//  VaultRecordPayload.swift
//  bbticker
//
//  Created by Aleh Fiodarau on 12/8/26.
//

import Foundation

enum VaultRecordPayloadError: Error, Equatable {
    case unsupportedSchema(Int)
    case invalidShape
}

/// The JSON that gets sealed. Never stored or sent unsealed.
struct VaultRecordPayload: Codable, Sendable, Equatable {
    static let currentSchemaVersion = 1

    let schemaVersion: Int
    let account: String
    /// Set for tombstones; nil for live credentials.
    let deletedAt: Date?
    /// Set for live credentials; nil for tombstones.
    let credential: CredentialPayload?

    init(credential: CredentialPayload, account: String) {
        self.schemaVersion = Self.currentSchemaVersion
        self.account = account
        self.deletedAt = nil
        self.credential = credential
    }

    init(deleting account: String, deletedAt: Date = .now) {
        self.schemaVersion = Self.currentSchemaVersion
        self.account = account
        self.deletedAt = deletedAt
        self.credential = nil
    }

    var isDeleted: Bool { deletedAt != nil }

    func validate() throws {
        guard schemaVersion == Self.currentSchemaVersion else {
            throw VaultRecordPayloadError.unsupportedSchema(schemaVersion)
        }
        switch (credential, deletedAt) {
        case (.some, .none), (.none, .some):
            break
        default:
            throw VaultRecordPayloadError.invalidShape
        }
    }
}
