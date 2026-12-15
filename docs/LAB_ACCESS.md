# Lab access key UI

The key icon beside **Tailscale VPN** opens an owner-only dialog. Opening or refreshing the dialog is read-only. Adding requires an explicit confirmation; retries are never automatic.

- The preset public key is owned by kovapilot, not bundled with KovaLink. Custom public keys are transient user input and are not persisted in app settings.
- Adding explains that SSH is enabled and holders of the matching private key can access the comma account (including sudo).
- The gateway enforces owner authorization and parked/offroad conditions. App controls are not a replacement for server checks.
- Hostname is taken only from a validated successful add response. Missing/malformed responses, mismatched write outcomes, or lost connectivity never produce a success/copy action.
- The dialog is bound to one live session and registered device identity. A device/session change clears hostname and disables subsequent actions until the dialog is reopened.
- Hostname is copied only on a user tap. It is not retained in settings or automatically sent to anyone.
- DNS/network accessibility is separate from key installation; adding a key does not share the device via Tailscale.

## Gateway contract

GET `/v1/lab-access`; POST `/v1/lab-access/install` with no body. Existing pinned session transport carries the owner token on Wi-Fi or VPN. Success is HTTP 200, no-store, containing:

- `key`: `state` (`installed`, `missing`, `outdated`), `comment`, `fingerprint`.
- `ssh`: boolean `enabled`, boolean `willEnable`, `user: comma`.
- `hostname`: actual hostname string or null.
- `canChange`: boolean; false disables add and explains parked/offroad requirement.
- Optional unused `tailscale` object or null; no sharing behavior depends on this field.
- POST-only `changed`: boolean `added`, nonnegative integer `replaced`, boolean `sshEnabled`.

Add requires `key.state: installed` and `ssh.enabled: true`; `changed.added: false` is a valid idempotent success. A null hostname still shows successful installation with an unavailable-hostname notice, but no copy action. Missing required fields, malformed hostnames or conflicting success states fail closed. HTTP 401/403 prompts owner verification, 409 asks for parked/offroad, 503 reports unavailable service. The app never retries writes automatically. There is no remove endpoint/UI, invite field, or credential storage in this feature.

## Verification

`flutter test test/lab_access_test.dart test/lab_access_dialog_test.dart`

`KOVA_SHOT_DIR=<review-dir> flutter test tool/screenshots/lab_access_capture_test.dart`

Tests use a local pinned TLS fake Gateway, not a live comma. Screenshots use synthetic `comma-test-device` only. These tests do not prove device-side key persistence or real SSH connectivity.

## User-supplied public keys

The existing preset-key action remains separate. `customKeysSupported: true` in GET status enables **공개키 직접 입력**; absent/false keeps only this new action disabled for older gateways. Paste one OpenSSH public-key line, review its SHA256 fingerprint and access warning, then explicitly confirm. Private keys, multiple lines, authorized_keys options and unsupported key types are rejected. The input dialog clears/disposes its controller; no clipboard read, persistence or logging is performed by this feature.

POST `/v1/lab-access/keys` sends JSON `{publicKey: <normalized line>}` over the same pinned owner session. The response uses the existing schema, but `key` describes the requested custom key, NOT the preset key. Success requires installed, SSH enabled, the exact requested fingerprint, and `changed.replaced == 0`. The UI does not relabel the preset key as installed; status refresh reads that independently. Writes are never retried automatically, including after timeouts or device switches.

ED25519, RSA >=2048 bits and NIST ECDSA p256/p384/p521 are supported; total input <=8192 UTF-8 bytes. App parsing checks binary structure, not ownership or ECDSA curve membership; the server is authoritative for key validity, authorization, safety state, duplicate/options conflict and byte-preserving storage.

Additional tests: `test/ssh_public_key_test.dart`, `test/custom_public_key_dialog_test.dart`. Tests use synthetic fixtures and a fake Gateway, not actual device keys.
