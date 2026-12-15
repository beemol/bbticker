//
//  VaultAPIClient.swift
//  bbticker
//
//  Endpoint semantics only: paths, request bodies, response decoding.
//  Transport mechanics live in VaultHTTPClient; error mapping in VaultErrorMapper.
//

import Foundation
import LLApiService
import LLDomain

protocol VaultAPIClientProtocol: Sendable {
    func createVault() async throws -> VaultMetaResponse
    func upsert(_ envelope: VaultRecordEnvelope) async throws -> UpsertVaultRecordResponse
    func pull(since: Int64, limit: Int) async throws -> VaultPullResponse
    func meta() async throws -> VaultMetaResponse
    func deleteVault() async throws
    
    // call /health endpoint
    func ping() async throws -> Bool

    /// Authenticated: stores/replaces the code-wrapped vault secrets.
    func putRecoveryBundle(_ bundle: VaultRecoveryBundle) async throws
    /// Unauthenticated: a new device calls this before it has an auth key.
    func getRecoveryBundle() async throws -> VaultRecoveryBundle
}

/// `@unchecked Sendable`: stores an immutable HTTP client; JSON coders are created
/// per call so no mutable state is shared.
struct VaultAPIClient: VaultAPIClientProtocol, @unchecked Sendable {
    private let http: any VaultHTTPClientProtocol
    private let vaultId: UUID
    private let authKey: String

    init(http: any VaultHTTPClientProtocol, vaultId: UUID, authKey: String) {
        self.http = http
        self.vaultId = vaultId
        self.authKey = authKey
    }

    init(
        connection: VaultConnection,
        urlSession: URLSessionProtocol,
        logger: LogsProtocol? = nil,
        analytics: (any AnalyticsManagerProtocol)? = nil
    ) {
        self.init(
            http: VaultHTTPClient(
                connection: connection,
                urlSession: urlSession,
                telemetry: VaultTelemetry(logger: logger, analytics: analytics)
            ),
            vaultId: connection.vaultId,
            authKey: connection.authKey
        )
    }

    // MARK: - Endpoints
    
    func ping() async throws -> Bool {
        let request = VaultRequest(
            method: .get,
            path: "v1/health",
            authenticated: false,
            endpoint: "health",
            timeout: 5
        )
        let data = try await http.send(request)
        let response = try decode([String : String].self, from: data)
        
        return !response.isEmpty
    }

    func createVault() async throws -> VaultMetaResponse {
        let body = try JSONEncoder().encode(
            CreateVaultRequest(id: vaultId, authKey: authKey)
        )
        let request = VaultRequest(
            method: .post,
            path: "v1/vaults",
            body: body,
            authenticated: false,
            endpoint: "vault_create"
        )
        let data = try await http.send(request)
        return try decode(VaultMetaResponse.self, from: data)
    }

    func upsert(_ envelope: VaultRecordEnvelope) async throws -> UpsertVaultRecordResponse {
        let body = try JSONEncoder().encode(UpsertVaultRecordRequest(envelope: envelope))
        let request = VaultRequest(
            method: .put,
            path: "\(recordsPath)/\(envelope.recordId)",
            body: body,
            endpoint: "vault_upsert"
        )
        let data = try await http.send(request)
        return try decode(UpsertVaultRecordResponse.self, from: data)
    }

    func pull(since: Int64, limit: Int = 500) async throws -> VaultPullResponse {
        let request = VaultRequest(
            method: .get,
            path: recordsPath,
            query: [
                "since": String(since),
                "limit": String(limit)
            ],
            endpoint: "vault_pull"
        )
        let data = try await http.send(request)
        return try decode(VaultPullResponse.self, from: data)
    }

    func meta() async throws -> VaultMetaResponse {
        let request = VaultRequest(
            method: .get,
            path: "v1/vaults/\(vaultId.uuidString)/meta",
            endpoint: "vault_meta"
        )
        let data = try await http.send(request)
        return try decode(VaultMetaResponse.self, from: data)
    }

    func deleteVault() async throws {
        let request = VaultRequest(
            method: .delete,
            path: "v1/vaults/\(vaultId.uuidString)",
            endpoint: "vault_delete"
        )
        _ = try await http.send(request) // 204, no body to decode
    }

    // MARK: - Recovery

    func putRecoveryBundle(_ bundle: VaultRecoveryBundle) async throws {
        let body = try JSONEncoder().encode(UpsertVaultRecoveryBundleRequest(bundle: bundle))
        let request = VaultRequest(
            method: .put,
            path: recoveryPath,
            body: body,
            endpoint: "vault_recovery_put"
        )
        _ = try await http.send(request)
    }

    func getRecoveryBundle() async throws -> VaultRecoveryBundle {
        let request = VaultRequest(
            method: .get,
            path: recoveryPath,
            authenticated: false,
            endpoint: "vault_recovery_get"
        )
        let data = try await http.send(request)
        return try decode(VaultRecoveryBundle.self, from: data)
    }

    // MARK: - Helpers

    private var recordsPath: String {
        "v1/vaults/\(vaultId.uuidString)/records"
    }

    private var recoveryPath: String {
        "v1/vaults/\(vaultId.uuidString)/recovery"
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw VaultTransportError.decodingFailed
        }
    }
}
