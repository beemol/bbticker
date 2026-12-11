//
//  VaultCode.swift
//  bbticker
//
//  User-chosen vault code: lowercase letters and digits, at least 12 chars.
//  It identifies the vault; the password protects its contents.
//

import Foundation
import CryptoKit

enum VaultCode {
    static let minimumLength = 12

    private static let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789")

    /// Trims surrounding whitespace, lowercases, and validates.
    /// Returns nil unless the result is at least `minimumLength` of a–z/0–9.
    static func normalized(_ input: String) -> String? {
        let lowered = input
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        guard lowered.count >= minimumLength else { return nil }
        guard lowered.allSatisfy({ allowed.contains($0) }) else { return nil }
        return lowered
    }

    /// Deterministic UUID so the server needs no code lookup. The password
    /// protects the payload; the code only locates it.
    static func vaultId(from code: String) -> UUID {
        let normalized = normalized(code) ?? code
        let digest = SHA256.hash(data: Data("bbticker.vault.code.v1:\(normalized)".utf8))

        var bytes = Array(digest.prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50   // version 5
        bytes[8] = (bytes[8] & 0x3F) | 0x80   // RFC 4122 variant

        let hex = bytes.map { String(format: "%02X", $0) }.joined()
        let groups = [
            String(hex.prefix(8)),
            String(hex.dropFirst(8).prefix(4)),
            String(hex.dropFirst(12).prefix(4)),
            String(hex.dropFirst(16).prefix(4)),
            String(hex.dropFirst(20))
        ]
        return UUID(uuidString: groups.joined(separator: "-"))!
    }
}
