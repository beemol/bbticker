//
//  VaultAPIClient.swift
//  bbticker
//
//  Created by Aleh Fiodarau on 12/7/26.
//

import Foundation
import LLApiService
import LLDomain

enum VaultTransportError: Error, Equatable {
    case badURL
    case invalidResponse
    case unauthorized
    case notFound
    case conflict(currentRecordVersion: Int64)
    case rejected(message: String?)     // 400 / 422: we sent something the server refused
    case payloadTooLarge
    case unsupportedSchema
    case server(status: Int, code: VaultAPIErrorCode?)
    case decodingFailed
}

protocol VaultAPIClientProtocol: Sendable {
    func createVault() async throws -> VaultMetaResponse
    func upsert(_ envelope: VaultRecordEnvelope) async throws -> UpsertVaultRecordResponse
    func pull(since: Int64, limit: Int) async throws -> VaultPullResponse
    func meta() async throws -> VaultMetaResponse
    func deleteVault() async throws
}

/// Immutable dependencies only, so `@unchecked Sendable` is safe here.
/// URLSession is thread-safe; `logger`/`analytics` are optional and actor-based.
final class VaultAPIClient: VaultAPIClientProtocol, @unchecked Sendable {
    private let connection: VaultConnection
    private let urlSession: URLSessionProtocol
    private let logger: LogsProtocol?
    private let analytics: (any AnalyticsManagerProtocol)?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(
        connection: VaultConnection,
        urlSession: URLSessionProtocol,
        logger: LogsProtocol? = nil,
        analytics: (any AnalyticsManagerProtocol)? = nil
    ) {
        self.connection = connection
        self.urlSession = urlSession
        self.logger = logger
        self.analytics = analytics
    }

    // MARK: - Endpoints

    func createVault() async throws -> VaultMetaResponse {
        try await perform(endpoint: "vault_create") {
            let body = try self.encoder.encode(
                CreateVaultRequest(id: self.connection.vaultId, authKey: self.connection.authKey)
            )
            let request = try self.makeRequest(
                method: "POST", path: "v1/vaults", body: body, authenticated: false
            )
            let data = try await self.send(request)
            return try self.decode(VaultMetaResponse.self, from: data)
        }
    }

    func upsert(_ envelope: VaultRecordEnvelope) async throws -> UpsertVaultRecordResponse {
        try await perform(endpoint: "vault_upsert") {
            let body = try self.encoder.encode(UpsertVaultRecordRequest(envelope: envelope))
            let path = "v1/vaults/\(self.connection.vaultId.uuidString)/records/\(envelope.recordId)"
            let request = try self.makeRequest(
                method: "PUT", path: path, body: body, authenticated: true
            )
            let data = try await self.send(request)
            return try self.decode(UpsertVaultRecordResponse.self, from: data)
        }
    }

    func pull(since: Int64, limit: Int = 500) async throws -> VaultPullResponse {
        try await perform(endpoint: "vault_pull") {
            let path = "v1/vaults/\(self.connection.vaultId.uuidString)/records"
            let request = try self.makeRequest(
                method: "GET",
                path: path,
                query: [
                    URLQueryItem(name: "since", value: String(since)),
                    URLQueryItem(name: "limit", value: String(limit))
                ],
                authenticated: true
            )
            let data = try await self.send(request)
            return try self.decode(VaultPullResponse.self, from: data)
        }
    }

    func meta() async throws -> VaultMetaResponse {
        try await perform(endpoint: "vault_meta") {
            let path = "v1/vaults/\(self.connection.vaultId.uuidString)/meta"
            let request = try self.makeRequest(method: "GET", path: path, authenticated: true)
            let data = try await self.send(request)
            return try self.decode(VaultMetaResponse.self, from: data)
        }
    }

    func deleteVault() async throws {
        try await perform(endpoint: "vault_delete") {
            let path = "v1/vaults/\(self.connection.vaultId.uuidString)"
            let request = try self.makeRequest(method: "DELETE", path: path, authenticated: true)
            _ = try await self.send(request) // 204, no body to decode
        }
    }

    // MARK: - Request building

    private func makeRequest(
        method: String,
        path: String,
        query: [URLQueryItem] = [],
        body: Data? = nil,
        authenticated: Bool
    ) throws -> URLRequest {
        var url = connection.baseURL.appending(path: path)
        if !query.isEmpty {
            guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
                throw VaultTransportError.badURL
            }
            components.queryItems = query
            guard let withQuery = components.url else {
                throw VaultTransportError.badURL
            }
            url = withQuery
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if authenticated {
            request.setValue("Bearer \(connection.authKey)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    // MARK: - Sending

    private func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await urlSession.data(for: request)

        guard let http = response as? HTTPURLResponse else {
            throw VaultTransportError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw mapError(status: http.statusCode, body: data)
        }
        return data
    }

    private func mapError(status: Int, body: Data) -> VaultTransportError {
        let payload = try? decoder.decode(VaultErrorResponse.self, from: body)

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
        case 401: return .unauthorized
        case 404: return .notFound
        case 409: return .conflict(currentRecordVersion: payload?.currentRecordVersion ?? 0)
        case 413: return .payloadTooLarge
        case 422: return .unsupportedSchema
        case 400: return .rejected(message: payload?.message)
        default:  return .server(status: status, code: payload?.code)
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try decoder.decode(type, from: data)
        } catch {
            throw VaultTransportError.decodingFailed
        }
    }

    // MARK: - Observability

    private func perform<T>(endpoint: String, _ operation: () async throws -> T) async throws -> T {
        do {
            let result = try await operation()
            if let analytics {
                await analytics.track(APIEvent.apiSuccess(endpoint: endpoint))
            }
            return result
        } catch {
            // Log only the endpoint and error kind — never the request body or token.
            logger?.log(
                type: .error,
                message: "Vault request \(endpoint) failed: \(shortDescription(error))",
                category: .api
            )
            if let analytics {
                await analytics.track(
                    APIEvent.apiFailure(endpoint: endpoint, error: shortDescription(error))
                )
            }
            throw error
        }
    }

    private func shortDescription(_ error: Error) -> String {
        switch error {
        case VaultTransportError.unauthorized: return "unauthorized"
        case VaultTransportError.notFound: return "not_found"
        case VaultTransportError.conflict: return "conflict"
        case VaultTransportError.payloadTooLarge: return "payload_too_large"
        case VaultTransportError.unsupportedSchema: return "unsupported_schema"
        case VaultTransportError.decodingFailed: return "decoding_failed"
        case VaultTransportError.invalidResponse: return "invalid_response"
        case VaultTransportError.badURL: return "bad_url"
        case VaultTransportError.rejected: return "rejected"
        case VaultTransportError.server(let status, _): return "server_\(status)"
        default: return "transport"
        }
    }
}
