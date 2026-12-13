# CredentialVault

End-to-end encrypted sync for exchange API keys across the user's own devices. The server stores only ciphertext; the vault code and master key never leave devices.

## Security model (v1)

- **E2E:** records are sealed with a master vault key (MVK) on device. The server never receives plaintext or the MVK.
- **Vault code is the only secret.** The user chooses it (lowercase `a–z`/`0–9`, at least 12 chars). It both locates the vault (its UUID is derived from it) and unwraps the recovery bundle. Anyone with the code has full access.
- **authKey is transport-only.** Bearer token for the API; the server stores its SHA-256. It cannot decrypt anything.
- **Single user, no accounts.** No device revocation or key rotation yet.

## Flow

```mermaid
flowchart LR
    CODE["Vault code"] --> RB["Recovery bundle (server)"] --> VS[("VaultSecrets in Keychain")]
    VS --> SY[VaultSyncService]
    CM[CredentialManager] <--> SY
    SY --> CR["VaultCrypto seal/open"] --> AC[VaultAPIClient] --> HC[VaultHTTPClient]
    HC -->|"ciphertext only"| DB[(Server)]
    SY <--> ST[("Versions in UserDefaults")]
```

Create: enter a code → derive `vaultId` → seal `VaultSecrets` with the code → `PUT /recovery` → push records.
Retrieve: code → `GET /recovery` → unlock → pull records.
Push: Keychain → `VaultRecordPayload` → JSON → seal → `PUT` (409 → re-seal at `current + 1`).
Pull: `GET` all → open → apply when `recordVersion > known`.

## Invariants

- `vaultId = UUID(SHA-256("bbticker.vault.code.v1:" + normalized code))`; no server-side code lookup.
- The code is used as the KDF passphrase (PBKDF2-HMAC-SHA256) for the recovery bundle.
- `recordId = base64url(HMAC-SHA256(idKey, "credential|" + account))`; the server cannot map it back to an account.
- AAD = `v1|<vaultId>|<recordId>|<keyVersion>|<recordVersion>|<deleted>`; changing metadata breaks decryption.
- `envelope.deleted` must equal `payload.isDeleted`.
- `recordVersion` is monotonic; the server rejects `<= current` with `409`.
- Sync versions live in UserDefaults; clearing them simply re-applies everything.
