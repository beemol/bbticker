//
//  VaultRequest.swift
//  bbticker
//
//  A single HTTP call described independently of URLSession.
//

import Foundation

struct VaultRequest: Sendable {
    enum Method: String, Sendable {
        case get = "GET"
        case post = "POST"
        case put = "PUT"
        case delete = "DELETE"
    }

    let method: Method
    let path: String
    let query: [String: String]
    let body: Data?
    let authenticated: Bool
    /// Stable label for logs and analytics, e.g. "vault_pull".
    let endpoint: String
    let timeout: TimeInterval?

    init(
        method: Method,
        path: String,
        query: [String: String] = [:],
        body: Data? = nil,
        authenticated: Bool = true,
        endpoint: String,
        timeout: TimeInterval? = nil
    ) {
        self.method = method
        self.path = path
        self.query = query
        self.body = body
        self.authenticated = authenticated
        self.endpoint = endpoint
        self.timeout = timeout
    }
}
