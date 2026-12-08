//
//  VaultSyncError.swift
//  bbticker
//
//  Created by Aleh Fiodarau on 12/8/26.
//

import Foundation

enum VaultSyncError: Error, Equatable {
    case conflictRetriesExhausted(recordId: String)
    case rollbackDetected(knownHead: Int64, serverHead: Int64)
    case unsupportedKeyVersion(recordId: String, found: Int)
    case recordOpenFailed(recordId: String)
    case invalidPayload(recordId: String)
    case payloadMismatch(recordId: String)
    case credentialWriteFailed(account: String, status: OSStatus)
    case credentialDeleteFailed(account: String, status: OSStatus)
}
