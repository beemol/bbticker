//
//  VaultHTTPClient.swift
//  bbticker
//
//  Transport mechanics only: build URLRequest, call URLSession, map failures.
//  Knows nothing about vault endpoints or response types.
//

import Foundation
import LLApiService

protocol VaultHTTPClientProtocol {
    func send(_ request: VaultRequest) async throws -> Data
}

/// `@unchecked Sendable`: every stored property is immutable and URLSession is
/// documented as thread-safe.
struct VaultHTTPClient: VaultHTTPClientProtocol, @unchecked Sendable {
    private let connection: VaultConnection
    private let urlSession: URLSessionProtocol
    private let telemetry: VaultTelemetry

    init(
        connection: VaultConnection,
        urlSession: URLSessionProtocol,
        telemetry: VaultTelemetry = VaultTelemetry()
    ) {
        self.connection = connection
        self.urlSession = urlSession
        self.telemetry = telemetry
    }

    func send(_ request: VaultRequest) async throws -> Data {
        do {
            let urlRequest = try makeURLRequest(request)
            let (data, response) = try await urlSession.data(for: urlRequest)

            guard let http = response as? HTTPURLResponse else {
                throw VaultTransportError.invalidResponse
            }
            guard (200..<300).contains(http.statusCode) else {
                throw VaultErrorMapper.map(status: http.statusCode, body: data)
            }

            await telemetry.recordSuccess(endpoint: request.endpoint)
            return data
        } catch {
            await telemetry.recordFailure(endpoint: request.endpoint, error: error)
            throw error
        }
    }

    private func makeURLRequest(_ request: VaultRequest) throws -> URLRequest {
        var url = connection.baseURL.appending(path: request.path)

        if !request.query.isEmpty {
            guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
                throw VaultTransportError.badURL
            }
            components.queryItems = request.query
                .sorted { $0.key < $1.key }
                .map { URLQueryItem(name: $0.key, value: $0.value) }
            guard let withQuery = components.url else {
                throw VaultTransportError.badURL
            }
            url = withQuery
        }

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = request.method.rawValue
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")

        if let body = request.body {
            urlRequest.httpBody = body
            urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        if request.authenticated {
            urlRequest.setValue("Bearer \(connection.authKey)", forHTTPHeaderField: "Authorization")
        }
        
        if let timeout = request.timeout {
            urlRequest.timeoutInterval = timeout
        }

        return urlRequest
    }
}
