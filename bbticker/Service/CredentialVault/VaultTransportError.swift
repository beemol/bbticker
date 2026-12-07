//
//  VaultTransportError.swift
//  bbticker
//
//  Typed failures produced by the vault transport layer.
//

import Foundation

enum VaultTransportError: Error, Equatable {
    case badURL
    case invalidResponse
    case unauthorized
    case notFound
    /// The server holds a newer record version. Re-seal at `currentRecordVersion + 1`.
    case conflict(currentRecordVersion: Int64)
    /// 400 / 422: this client sent something the server refused.
    case rejected(message: String?)
    case payloadTooLarge
    case unsupportedSchema
    case server(status: Int, code: String?)
    case decodingFailed
}
