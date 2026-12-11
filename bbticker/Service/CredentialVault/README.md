# CredentialVault

End-to-end encrypted sync for exchange API keys across the user's own devices. The server stores only ciphertext; the master vault key and password never leave devices.

## Security model (v1)

- **E2E:** records are sealed with a master vault key (MVK) on device. The server never receives plaintext or the MVK.
- **Vault code + password.** Device 1 asks for a code (lowercase a–z/0–9, at least 12 chars) and a password. The code identifies the vault; the password unwraps a recovery bundle stored on the server. Both are needed to set up another device.
- **authKey is transport-only.** Bearer token for the API; the server stores its SHA-256. It cannot decrypt anything.
- **Single user, no accounts.** Anyone with the code + password can retrieve the vault.

## Flow

```mermaid
flowchart LR
    CODE["Vault code + password"] --> RB["Recovery bundle (server)"] --> VS[("VaultSecrets in Keychain")]
    VS --> SY[VaultSyncService]
    CM[CredentialManager] <--> SY
    SY --> CR["VaultCrypto seal/open"] --> AC[VaultAPIClient] --> HC[VaultHTTPClient]
    HC -->|"ciphertext only"| DB[(Server)]
    SY <--> ST[("Versions in UserDefaults")]
```

Create: enter a code + password → derive `vaultId` → seal `VaultSecrets` with the password → `PUT /recovery` → push records.
Retrieve: code + password → `GET /recovery` → unlock → pull records.
Push: Keychain → `VaultRecordPayload` → JSON → seal → `PUT` (409 → re-seal at `current + 1`).
Pull: `GET` all → open → apply when `recordVersion > known`.

## Invariants

- `vaultId = UUID(SHA-256("bbticker.vault.code.v1:" + normalized code))`; no server-side code lookup.
- `recordId = base64url(HMAC-SHA256(idKey, "credential|" + account))`; the server cannot map it back to an account.
- AAD = `v1|<vaultId>|<recordId>|<keyVersion>|<recordVersion>|<deleted>`; changing metadata breaks decryption.
- `envelope.deleted` must equal `payload.isDeleted`.
- `recordVersion` is monotonic; the server rejects `<= current` with `409`.
- Sync versions live in UserDefaults; clearing them simply re-applies everything.
