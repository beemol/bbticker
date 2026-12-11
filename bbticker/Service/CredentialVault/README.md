# CredentialVault

End-to-end encrypted sync for exchange API keys. The server stores only ciphertext; the vault key never leaves devices (except through the pairing QR).

## Security model (v1)

- **E2E:** records are sealed with a master vault key (MVK) on device. The server never receives plaintext or the MVK.
- **Pairing QR = full access.** It contains `vaultId`, MVK, `authKey` and endpoint. Treat it as a password: one-time display, short TTL, never screenshot or log.
- **authKey is transport-only.** Bearer token for the API; the server stores its SHA-256. It cannot decrypt anything.
- **No recovery yet.** Losing every device that holds the MVK loses the vault.

## Flow

```mermaid
flowchart LR
    QR["Pairing QR (secrets)"] --> VS[("VaultSecrets in Keychain")]
    VS --> SY[VaultSyncService]
    CM[CredentialManager] <--> SY
    SY --> CR["VaultCrypto seal/open"] --> AC[VaultAPIClient] --> HC[VaultHTTPClient]
    HC -->|"ciphertext only"| DB[(Server)]
    SY <--> ST[("Versions in UserDefaults")]
```

Push: Keychain → `VaultRecordPayload` → JSON → seal → `PUT`.
Pull: `GET ?since=cursor` → open → validate → apply to Keychain if newer (409 → re-seal at `current + 1`).

## Invariants

- `recordId = base64url(HMAC-SHA256(idKey, "credential|" + account))`; the server cannot map it back to an account.
- AAD = `v1|<vaultId>|<recordId>|<keyVersion>|<recordVersion>|<deleted>`; changing metadata breaks decryption.
- `envelope.deleted` must equal `payload.isDeleted`.
- `recordVersion` is monotonic; the server rejects `<= current` with `409`.
- Sync state resets on corruption: cursor 0 re-pulls everything, which is safe.
