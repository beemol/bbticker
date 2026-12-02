//
//  PrimeXBTSigner.swift
//  LLDomain
//
//  Ed25519 request signing for PrimeXBT.
//

import Foundation
import LLDomain
import CryptoKit

/// Signs a PrimeXBT request payload with the account's Ed25519 key.
///
/// PrimeXBT issues the secret as a base64-encoded PKCS#8 Ed25519 private key.
/// `Curve25519.Signing.PrivateKey` wants the raw 32-byte seed, so the PKCS#8
/// wrapper is stripped before signing. The result is the base64 signature
/// expected in the `X-API-SIGNATURE` header.
public struct PrimeXBTSigner: RequestSigner {
    public init() {}

    public func sign(payload: String, secret: String) throws -> String {
        let base64 = secret.filter { !$0.isWhitespace }

        guard let payloadData = payload.data(using: .utf8),
              let der = Data(base64Encoded: base64) else {
            throw APIError.invalidRequest
        }

        let seed = try Self.ed25519Seed(fromPKCS8: der)

        do {
            let privateKey = try Curve25519.Signing.PrivateKey(rawRepresentation: seed)
            let signature = try privateKey.signature(for: payloadData)
            return signature.base64EncodedString()
        } catch {
            throw APIError.invalidRequest
        }
    }

    /// Fixed DER prefix of a PKCS#8 Ed25519 private key without attributes:
    /// SEQUENCE, version 0, AlgorithmIdentifier 1.3.101.112, OCTET STRING
    /// wrapping an OCTET STRING of the 32-byte seed.
    private static let pkcs8Prefix: [UInt8] = [
        0x30, 0x2e, 0x02, 0x01, 0x00,
        0x30, 0x05, 0x06, 0x03, 0x2b, 0x65, 0x70,
        0x04, 0x22, 0x04, 0x20
    ]

    static func ed25519Seed(fromPKCS8 der: Data) throws -> Data {
        let bytes = [UInt8](der)
        guard bytes.count == pkcs8Prefix.count + 32,
              Array(bytes.prefix(pkcs8Prefix.count)) == pkcs8Prefix else {
            throw APIError.invalidRequest
        }
        return Data(bytes.suffix(32))
    }
}
