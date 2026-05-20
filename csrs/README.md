# CSR enrollment inbox (NDA relayer team → Fabric domain team)

Place each request in a subdirectory of `pending/`:

```text
csrs/pending/<request-id>/
  request.yaml
  identity.csr.pem
```

## `request.yaml` (required)

```yaml
request_id: relayer-mirror-20250520
identity_name: ndarelayer-mirror
identity_folder: NDARelayerMirror@org1.example.com
org: org1
role: mirror          # mirror | read
requested_by: NDA Team
notes: Production relayer mirror identity
csr_file: identity.csr.pem
```

| Field | Required | Notes |
|-------|----------|-------|
| `identity_name` | yes | Fabric CA registration name |
| `identity_folder` | yes | MSP folder label (e.g. `User@org1.example.com`) |
| `org` | yes | `org1` or `org2` (stock Fabric test network) |
| `role` | no | `mirror` or `read` (ops label) |
| `csr_file` | no | defaults to `identity.csr.pem` |

## NDA team: generate CSR (keep private key)

```bash
openssl ecparam -name prime256v1 -genkey -noout -out relayer-mirror.key
openssl req -new -key relayer-mirror.key -out identity.csr.pem \
  -subj "/CN=NDARelayerMirror@org1.example.com/O=Org1/C=US"
```

Send **only** `request.yaml` + `identity.csr.pem` to the Fabric domain team. **Never send `relayer-mirror.key`.**

## Fabric domain team: review

```bash
./scripts/csr-review.sh list
./scripts/csr-review.sh show relayer-mirror-20250520
./scripts/csr-review.sh accept relayer-mirror-20250520
./scripts/csr-review.sh reject relayer-mirror-20250520 --reason "Invalid subject CN"
```

On **accept**, the signed certificate and `onboarding.json` (peer endpoint, `client_id`, channel name) are written to `csrs/approved/<request-id>/`.

For **mirror** identities, add `client_id` from `onboarding.json` to `ndacheckpoint` via `Initialize` / `AddMirrorSubmitter`.
