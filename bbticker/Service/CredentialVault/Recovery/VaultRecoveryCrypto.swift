//
//  VaultRecoveryCrypto.swift
//  bbticker
//
//  Code-wrapped vault secrets. The vault code is the only secret; it never
//  leaves the device, and the server stores only the sealed bundle.
//

import Foundation
import CryptoKit
import CommonCrypto
import Security
import LLDomain

enum VaultRecoveryCryptoError: Error, Equatable {
    case unsupportedKDF(VaultKDFAlgorithm)
    case invalidBundle(VaultRecoveryBundleError)
    case keyDerivationFailed(Int32)
    case randomGenerationFailed(OSStatus)
    case authenticationFailed
    case invalidPayload
}

struct VaultRecoveryCrypto {
    static let saltByteCount = 16
    static let keyByteCount = 32

    // MARK: - Seal

    func makeBundle(
        secrets: VaultSecrets,
        passphrase: String,
        iterations: Int = VaultKDFParameters.defaultPBKDF2Iterations,
        salt: Data? = nil
    ) throws -> VaultRecoveryBundle {
        let payload = VaultRecoveryPayload(secrets: secrets)
        try payload.validate()

        let saltData = try salt ?? Self.randomSalt()
        let kdf = VaultKDFParameters.pbkdf2SHA256(
            salt: Base64URL.encode(saltData),
            iterations: iterations
        )
        let kek = try deriveKey(passphrase: passphrase, salt: saltData, iterations: iterations)
        let aad = additionalAuthenticatedData(
            vaultId: secrets.vaultId,
            kdf: kdf,
            schemaVersion: VaultRecoveryBundle.currentSchemaVersion
        )
        let plaintext = try JSONEncoder().encode(payload)
        let nonce = AES.GCM.Nonce()
        let sealedBox = try AES.GCM.seal(
            plaintext,
            using: kek,
            nonce: nonce,
            authenticating: aad
        )

        var sealed = Data(sealedBox.ciphertext)
        sealed.append(contentsOf: sealedBox.tag)

        let bundle = VaultRecoveryBundle(
            vaultId: secrets.vaultId,
            kdf: kdf,
            nonce: Base64URL.encode(Data(sealedBox.nonce)),
            sealed: Base64URL.encode(sealed)
        )
        try bundle.validate()
        return bundle
    }

    // MARK: - Unlock

    func unlock(bundle: VaultRecoveryBundle, passphrase: String) throws -> VaultSecrets {
        do {
            try bundle.validate()
        } catch let error as VaultRecoveryBundleError {
            throw VaultRecoveryCryptoError.invalidBundle(error)
        }

        guard bundle.kdf.algorithm == .pbkdf2SHA256 else {
            throw VaultRecoveryCryptoError.unsupportedKDF(bundle.kdf.algorithm)
        }
        guard let iterations = bundle.kdf.iterations else {
            throw VaultRecoveryCryptoError.invalidBundle(.invalidKDF)
        }
        guard let salt = Base64URL.decode(bundle.kdf.salt) else {
            throw VaultRecoveryCryptoError.invalidBundle(.invalidSalt)
        }
        guard let nonceData = Base64URL.decode(bundle.nonce) else {
            throw VaultRecoveryCryptoError.invalidBundle(.invalidNonce)
        }
        guard let combined = Base64URL.decode(bundle.sealed), combined.count >= 16 else {
            throw VaultRecoveryCryptoError.invalidBundle(.invalidSealedPayload)
        }

        let kek = try deriveKey(passphrase: passphrase, salt: salt, iterations: iterations)
        let aad = additionalAuthenticatedData(
            vaultId: bundle.vaultId,
            kdf: bundle.kdf,
            schemaVersion: bundle.schemaVersion
        )

        let plaintext: Data
        do {
            let nonce = try AES.GCM.Nonce(data: nonceData)
            let box = try AES.GCM.SealedBox(
                nonce: nonce,
                ciphertext: combined.dropLast(16),
                tag: combined.suffix(16)
            )
            plaintext = try AES.GCM.open(box, using: kek, authenticating: aad)
        } catch {
            // Wrong code, tampered bundle, or mismatched AAD.
            throw VaultRecoveryCryptoError.authenticationFailed
        }

        let payload: VaultRecoveryPayload
        do {
            payload = try JSONDecoder().decode(VaultRecoveryPayload.self, from: plaintext)
            try payload.validate()
        } catch {
            throw VaultRecoveryCryptoError.invalidPayload
        }

        guard payload.vaultId == bundle.vaultId else {
            throw VaultRecoveryCryptoError.invalidPayload
        }

        do {
            return try payload.makeSecrets()
        } catch {
            throw VaultRecoveryCryptoError.invalidPayload
        }
    }

    // MARK: - KDF

    private func deriveKey(passphrase: String, salt: Data, iterations: Int) throws -> SymmetricKey {
        // Normalize so the same typed code always yields the same bytes.
        let normalized = passphrase.precomposedStringWithCompatibilityMapping
        let passphraseBytes = Array(normalized.utf8CString)
        let passphraseLength = passphraseBytes.count - 1 // exclude NUL

        var derived = [UInt8](repeating: 0, count: Self.keyByteCount)

        let status = derived.withUnsafeMutableBytes { derivedBuffer in
            salt.withUnsafeBytes { saltBuffer in
                passphraseBytes.withUnsafeBufferPointer { passphraseBuffer in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passphraseBuffer.baseAddress,
                        passphraseLength,
                        saltBuffer.bindMemory(to: UInt8.self).baseAddress,
                        salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        UInt32(iterations),
                        derivedBuffer.bindMemory(to: UInt8.self).baseAddress,
                        Self.keyByteCount
                    )
                }
            }
        }

        guard status == kCCSuccess else {
            throw VaultRecoveryCryptoError.keyDerivationFailed(status)
        }

        return SymmetricKey(data: Data(derived))
    }

    private static func randomSalt() throws -> Data {
        var bytes = [UInt8](repeating: 0, count: saltByteCount)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        guard status == errSecSuccess else {
            throw VaultRecoveryCryptoError.randomGenerationFailed(status)
        }
        return Data(bytes)
    }

    // MARK: - AAD

    private func additionalAuthenticatedData(
        vaultId: UUID,
        kdf: VaultKDFParameters,
        schemaVersion: Int
    ) -> Data {
        let parameters: String
        switch kdf.algorithm {
        case .pbkdf2SHA256:
            parameters = "iterations=\(kdf.iterations ?? 0)"
        case .argon2id:
            parameters = "memory=\(kdf.memoryKiB ?? 0);parallelism=\(kdf.parallelism ?? 0);iterations=\(kdf.iterations ?? 0)"
        }

        let header = "bbticker.recovery.v1|\(schemaVersion)|\(vaultId.uuidString)|\(kdf.algorithm.rawValue)|\(parameters)|\(kdf.salt)"
        return Data(header.utf8)
    }
}
