//
//  VaultErrorMapper.swift
//  bbticker
//
//  Pure mapping from HTTP status + error body to a typed transport error.
//  No networking, so it is testable with literals only.
//

import Foundation
import LLDomain

enum VaultErrorMapper {
    static func map(status: Int, body: Data) -> VaultTransportError {
        let payload = try? JSONDecoder().decode(VaultErrorResponse.self, from: body)

        switch payload?.code {
        case .unauthorized?:
            return .unauthorized
        case .notFound?:
            return .notFound
        case .conflict?:
            return .conflict(currentRecordVersion: payload?.currentRecordVersion ?? 0)
        case .payloadTooLarge?:
            return .payloadTooLarge
        case .unsupportedSchema?:
            return .unsupportedSchema
        case .invalidRequest?:
            return .rejected(message: payload?.message)
        case .internalError?, .none:
            break
        }

        // Fall back to status codes when the body isn't our contract shape.
        switch status {
        case 401:
            return .unauthorized
        case 404:
            return .notFound
        case 409:
            return .conflict(currentRecordVersion: payload?.currentRecordVersion ?? 0)
        case 413:
            return .payloadTooLarge
        case 422:
            return .unsupportedSchema
        case 400:
            return .rejected(message: payload?.message)
        default:
            return .server(status: status, code: payload?.code.rawValue)
        }
    }
}
