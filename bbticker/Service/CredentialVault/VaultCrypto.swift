//
//  VaultCryptoError.swift
//  bbticker
//
//  Created by Aleh Fiodarau on 12/7/26.
//


import Foundation
import CryptoKit
import LLDomain

enum VaultCryptoError: Error, Equatable {
    case invalidMasterKeyLength
    case wrongKeyVersion(expected: Int, found: Int)
    case invalidBase64URL
    case invalidNonce
    case invalidSealedPayload
    case authenticationFailed
}

/// Seals and opens credential records
struct VaultCrypto: Sendable {
    let vaultId: UUID
    let keyVersion: Int

    private let encryptionKey: SymmetricKey
    private let recordIDKey: SymmetricKey

    init(masterKey: SymmetricKey, vaultId: UUID, keyVersion: Int) throws {
        guard masterKey.bitCount == 256 else {
            throw VaultCryptoError.invalidMasterKeyLength
        }
        self.vaultId = vaultId
        self.keyVersion = keyVersion

        // HKDF separates purposes: same MVK, different outputs, no key reuse.
        // HKDF salt = vaultId.uuidString. Two vaults with (hypothetically) the same MVK still derive unrelated keys.
        // Using the UUID string rather than raw bytes keeps it readable in the AAD and stable across platforms.
        let salt = Data(vaultId.uuidString.utf8)
        self.encryptionKey = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: masterKey,
            salt: salt,
            info: Data("bbticker.vault.enc.v1".utf8),
            outputByteCount: 32
        )
        self.recordIDKey = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: masterKey,
            salt: salt,
            info: Data("bbticker.vault.id.v1".utf8),
            outputByteCount: 32
        )
    }

    // MARK: - Keys

    static func generateMasterKey() -> SymmetricKey {
        SymmetricKey(size: .bits256)
    }

    /// Independent bearer credential. Store it next to the MVK; never derive it from the MVK.
    static func generateAuthKey() -> String {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        return Base64URL.encode(Data(bytes))
    }

    // MARK: - Record identity

    /// Deterministic, opaque, stable across devices for the same vault + account.
    func recordID(forAccount account: String) -> String {
        let mac = HMAC<SHA256>.authenticationCode(
            for: Data(("credential|" + account).utf8),
            using: recordIDKey
        )
        return Base64URL.encode(Data(mac))
    }

    // MARK: - Seal / open

    func seal(_ plaintext: Data, recordID: String, recordVersion: Int64, deleted: Bool) throws -> VaultRecordEnvelope {
        let nonce = AES.GCM.Nonce()
        let aad = additionalAuthenticatedData(
            recordID: recordID,
            recordVersion: recordVersion,
            deleted: deleted
        )

        let sealedBox = try AES.GCM.seal(
            plaintext,
            using: encryptionKey,
            nonce: nonce,
            authenticating: aad
        )

        // Envelope contract: nonce separate, sealed = ciphertext || tag.
        var sealed = Data(sealedBox.ciphertext)
        sealed.append(contentsOf: sealedBox.tag)

        return VaultRecordEnvelope(
            recordId: recordID,
            keyVersion: keyVersion,
            recordVersion: recordVersion,
            nonce: Base64URL.encode(Data(sealedBox.nonce)),
            sealed: Base64URL.encode(sealed),
            deleted: deleted
        )
    }

    func open(_ envelope: VaultRecordEnvelope) throws -> Data {
        guard envelope.keyVersion == keyVersion else {
            throw VaultCryptoError.wrongKeyVersion(expected: keyVersion, found: envelope.keyVersion)
        }
        guard let nonceData = Base64URL.decode(envelope.nonce) else {
            throw VaultCryptoError.invalidBase64URL
        }
        guard nonceData.count == 12 else {
            throw VaultCryptoError.invalidNonce
        }
        guard let combined = Base64URL.decode(envelope.sealed) else {
            throw VaultCryptoError.invalidBase64URL
        }
        guard combined.count >= 16 else {
            throw VaultCryptoError.invalidSealedPayload
        }

        let ciphertext = combined.dropLast(16)
        let tag = combined.suffix(16)

        do {
            let nonce = try AES.GCM.Nonce(data: nonceData)
            let box = try AES.GCM.SealedBox(nonce: nonce, ciphertext: ciphertext, tag: tag)
            let aad = additionalAuthenticatedData(
                recordID: envelope.recordId,
                recordVersion: envelope.recordVersion,
                deleted: envelope.deleted
            )
            return try AES.GCM.open(box, using: encryptionKey, authenticating: aad)
        } catch {
            // Wrong key, tampered ciphertext/nonce/tag, or mismatched AAD all land here.
            throw VaultCryptoError.authenticationFailed
        }
    }

    // MARK: - AAD

    // fields like recordVersion and deleted travel outside the ciphertext, so the server could change them.
    // The AAD is glued to the authentication tag: if the metadata used at open doesn’t exactly match what was used at seal, decryption fails.
    private func additionalAuthenticatedData(recordID: String, recordVersion: Int64, deleted: Bool) -> Data {
        let header = "v1|\(vaultId.uuidString)|\(recordID)|\(keyVersion)|\(recordVersion)|\(deleted ? 1 : 0)"
        return Data(header.utf8)
    }
}
