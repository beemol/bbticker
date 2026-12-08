//
//  VaultTelemetry.swift
//  bbticker
//
//  Logging and analytics for vault HTTP calls. Kept out of the transport types so
//  adding or changing a metric never touches endpoint logic.
//

import Foundation
import LLDomain

struct VaultTelemetry: @unchecked Sendable {
    let logger: LogsProtocol?
    let analytics: (any AnalyticsManagerProtocol)?

    init(
        logger: LogsProtocol? = nil,
        analytics: (any AnalyticsManagerProtocol)? = nil
    ) {
        self.logger = logger
        self.analytics = analytics
    }

    func recordSuccess(endpoint: String) async {
        guard let analytics else { return }
        await analytics.track(APIEvent.apiSuccess(endpoint: endpoint))
    }

    func recordFailure(endpoint: String, error: Error) async {
        let reason = Self.describe(error)

        // Log only the endpoint and a coarse error category — never bodies or tokens.
        logger?.log(
            type: .error,
            message: "Vault request \(endpoint) failed: \(reason)",
            category: .api
        )

        guard let analytics else { return }
        await analytics.track(APIEvent.apiFailure(endpoint: endpoint, error: reason))
    }

    private static func describe(_ error: Error) -> String {
        switch error {
        case VaultTransportError.badURL:
            return "bad_url"
        case VaultTransportError.invalidResponse:
            return "invalid_response"
        case VaultTransportError.unauthorized:
            return "unauthorized"
        case VaultTransportError.notFound:
            return "not_found"
        case VaultTransportError.conflict:
            return "conflict"
        case VaultTransportError.rejected:
            return "rejected"
        case VaultTransportError.payloadTooLarge:
            return "payload_too_large"
        case VaultTransportError.unsupportedSchema:
            return "unsupported_schema"
        case VaultTransportError.decodingFailed:
            return "decoding_failed"
        case VaultTransportError.server(let status, _):
            return "server_\(status)"
        default:
            return "transport"
        }
    }
}
