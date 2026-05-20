#!/usr/bin/env bash
# Review CSR enrollment requests from the NDA relayer team (accept / reject).
#
# Usage:
#   ./scripts/csr-review.sh list
#   ./scripts/csr-review.sh show <request-id>
#   ./scripts/csr-review.sh accept <request-id> [--enroll-secret <secret>]
#   ./scripts/csr-review.sh reject <request-id> [--reason "text"]
#
# Pending requests live under csrs/pending/<request-id>/:
#   request.yaml   — metadata (org, identity_name, identity_folder, role, …)
#   identity.csr.pem — PEM CSR from NDA (private key stays with NDA)
#
# On accept: registers with Fabric CA, signs CSR, writes approved bundle + client_id.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=lib/config.sh
source "$SCRIPT_DIR/lib/config.sh"

ensure_fabric_bin_on_path
TN="$(test_network_dir)"

if [[ -f "$ROOT/.env" ]]; then
  # shellcheck disable=SC1091
  set -a && source "$ROOT/.env" && set +a
fi
CHANNEL_NAME="${CHANNEL_NAME:-fabric-local}"

CSR_INBOX="$ROOT/csrs/pending"
CSR_APPROVED="$ROOT/csrs/approved"
CSR_REJECTED="$ROOT/csrs/rejected"

require_cmd() {
  for c in "$@"; do
    command -v "$c" >/dev/null 2>&1 || {
      echo "missing required command: $c" >&2
      exit 1
    }
  done
}

usage() {
  sed -n '2,12p' "$0"
  exit "${1:-0}"
}

yaml_get() {
  local file="$1" key="$2"
  awk -v k="$key" '
    $1 == k ":" {
      sub(/^[^:]*:[[:space:]]*/, "", $0)
      gsub(/^"|"$/, "", $0)
      print $0
      exit
    }
  ' "$file"
}

request_dir() {
  echo "$CSR_INBOX/$1"
}

load_request() {
  REQUEST_ID="$1"
  REQ_DIR="$(request_dir "$REQUEST_ID")"
  REQ_META="$REQ_DIR/request.yaml"
  if [[ ! -d "$REQ_DIR" ]]; then
    echo "pending request not found: $REQUEST_ID ($REQ_DIR)" >&2
    return 1
  fi
  if [[ ! -f "$REQ_META" ]]; then
    echo "missing request.yaml in $REQ_DIR" >&2
    return 1
  fi
  REQ_ORG="$(yaml_get "$REQ_META" org)"
  REQ_IDENTITY_NAME="$(yaml_get "$REQ_META" identity_name)"
  REQ_IDENTITY_FOLDER="$(yaml_get "$REQ_META" identity_folder)"
  REQ_ROLE="$(yaml_get "$REQ_META" role)"
  REQ_CSR_FILE="$(yaml_get "$REQ_META" csr_file)"
  REQ_CSR_PATH="$REQ_DIR/${REQ_CSR_FILE:-identity.csr.pem}"
  if [[ ! -f "$REQ_CSR_PATH" ]]; then
    echo "missing CSR: $REQ_CSR_PATH" >&2
    return 1
  fi
  for v in REQ_ORG REQ_IDENTITY_NAME REQ_IDENTITY_FOLDER; do
    if [[ -z "${!v}" ]]; then
      echo "request.yaml missing required field for $v" >&2
      return 1
    fi
  done
}


cmd_list() {
  shopt -s nullglob
  local dirs=("$CSR_INBOX"/*/)
  if [[ ${#dirs[@]} -eq 0 ]]; then
    echo "No pending CSR requests in $CSR_INBOX"
    return 0
  fi
  printf "%-24s %-8s %-20s %-10s\n" "REQUEST_ID" "ORG" "IDENTITY" "ROLE"
  for d in "${dirs[@]}"; do
    local id meta org name role
    id="$(basename "${d%/}")"
    [[ "$id" == _* ]] && continue
    meta="$d/request.yaml"
    [[ -f "$meta" ]] || continue
    org="$(yaml_get "$meta" org)"
    name="$(yaml_get "$meta" identity_name)"
    role="$(yaml_get "$meta" role)"
    printf "%-24s %-8s %-20s %-10s\n" "$id" "$org" "$name" "${role:-—}"
  done
}

cmd_show() {
  load_request "$1"
  echo "Request:     $REQUEST_ID"
  echo "Org:         $REQ_ORG"
  echo "Identity:    $REQ_IDENTITY_NAME"
  echo "Folder:      $REQ_IDENTITY_FOLDER"
  echo "Role:        ${REQ_ROLE:-—}"
  echo "CSR:         $REQ_CSR_PATH"
  echo -n "Subject:     "
  openssl req -in "$REQ_CSR_PATH" -noout -subject 2>/dev/null || echo "(invalid CSR)"
}

random_secret() {
  openssl rand -hex 16
}

csr_common_name() {
  openssl req -in "$1" -noout -subject 2>/dev/null \
    | sed -n 's|.*CN=\([^,/]*\).*|\1|p'
}

resolve_enrollment_id() {
  local csr_path="$1"
  local cn
  cn="$(csr_common_name "$csr_path")"
  if [[ -z "$cn" ]]; then
    echo "could not read CN from CSR: $csr_path" >&2
    return 1
  fi
  if [[ "$cn" == "$REQ_IDENTITY_FOLDER" || "$cn" == "$REQ_IDENTITY_NAME" ]]; then
    echo "$cn"
    return 0
  fi
  echo "CSR CN ($cn) must match identity_name or identity_folder in request.yaml" >&2
  return 1
}

cmd_accept() {
  local request_id="$1"
  shift
  local enroll_secret=""
  local enroll_secret_provided=false
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --enroll-secret)
        enroll_secret="$2"
        enroll_secret_provided=true
        shift 2
        ;;
      *)
        echo "unknown option: $1" >&2
        usage 1
        ;;
    esac
  done

  require_cmd openssl awk python3
  if ! command -v fabric-ca-client >/dev/null 2>&1; then
    echo "missing required command: fabric-ca-client" >&2
    echo "Run ./scripts/bootstrap.sh to install Fabric binaries under fabric-samples/bin/." >&2
    exit 1
  fi
  require_network_up
  load_request "$request_id"

  local enroll_id
  enroll_id="$(resolve_enrollment_id "$REQ_CSR_PATH")"

  local caname admin_home tls_cert users_root enroll_url
  caname="$(ca_field "$REQ_ORG" caname)"
  enroll_url="$(ca_field "$REQ_ORG" enroll_url)"
  admin_home="$(ca_field "$REQ_ORG" admin_home)"
  tls_cert="$(ca_field "$REQ_ORG" tls_cert)"
  users_root="$(ca_field "$REQ_ORG" users_root)"

  if [[ -z "$enroll_secret" ]]; then
    enroll_secret="$(random_secret)"
  fi

  local out_dir approved_bundle msp_dir signcert
  out_dir="$CSR_APPROVED/$REQUEST_ID"
  approved_bundle="$out_dir"
  msp_dir="$approved_bundle/msp"
  mkdir -p "$msp_dir"

  cd "$TN"

  export FABRIC_CA_CLIENT_HOME="${PWD}/${admin_home}"
  local ca_tls="${PWD}/${tls_cert}"

  echo "==> Register ${enroll_id} with ${caname} (org ${REQ_ORG})"
  if ! fabric-ca-client register \
    --caname "$caname" \
    --id.name "$enroll_id" \
    --id.secret "$enroll_secret" \
    --id.type client \
    --id.maxenrollments 1 \
    --tls.certfiles "$ca_tls" 2>"$approved_bundle/register.log"; then
    if ! grep -qi "already registered" "$approved_bundle/register.log"; then
      cat "$approved_bundle/register.log" >&2
      echo "register failed; see $approved_bundle/register.log" >&2
      exit 1
    fi
    echo "    (identity already registered — continuing with CSR enroll)"
    if [[ "$enroll_secret_provided" != true ]]; then
      echo "Identity '$enroll_id' is already registered. Re-run with --enroll-secret <secret>." >&2
      exit 1
    fi
  fi

  echo "==> Sign CSR and enroll"
  chmod +x "$ROOT/scripts/lib/enroll-external-csr.py" 2>/dev/null || true
  if ! "$ROOT/scripts/lib/enroll-external-csr.py" \
    --url "$enroll_url" \
    --caname "$caname" \
    --enroll-id "$enroll_id" \
    --secret "$enroll_secret" \
    --csr "$REQ_CSR_PATH" \
    --tls-cert "$ca_tls" \
    --msp-dir "$msp_dir"; then
    echo "CSR enroll failed; if the identity was registered earlier, retry with --enroll-secret" >&2
    exit 1
  fi

  local org_msp_config="${PWD}/${admin_home%/}/msp/config.yaml"
  if [[ -f "$org_msp_config" ]]; then
    cp "$org_msp_config" "$msp_dir/config.yaml"
  fi

  signcert="$msp_dir/signcerts/cert.pem"
  if [[ ! -f "$signcert" ]]; then
    signcert="$(find "$msp_dir/signcerts" -name '*.pem' | head -1)"
  fi
  if [[ ! -f "$signcert" ]]; then
    echo "enroll succeeded but signcert not found under $msp_dir/signcerts" >&2
    exit 1
  fi

  local client_id channel network_name peer_endpoint tls_hostname msp_id
  client_id="$(client_id_from_cert "$signcert")"
  channel="$CHANNEL_NAME"
  network_name="fabric-samples"
  msp_id="$(peer_field "$REQ_ORG" msp_id)"
  peer_endpoint="$(peer_field "$REQ_ORG" endpoint)"
  tls_hostname="$(peer_field "$REQ_ORG" tls_hostname)"

  cat >"$approved_bundle/onboarding.json" <<EOF
{
  "request_id": "${REQUEST_ID}",
  "network_name": "${network_name}",
  "channel_name": "${channel}",
  "org": "${REQ_ORG}",
  "msp_id": "${msp_id}",
  "identity_name": "${REQ_IDENTITY_NAME}",
  "identity_folder": "${REQ_IDENTITY_FOLDER}",
  "role": "${REQ_ROLE:-}",
  "client_id": "${client_id}",
  "peer_endpoint": "${peer_endpoint}",
  "tls_hostname": "${tls_hostname}",
  "signcert_path": "msp/signcerts/cert.pem",
  "notes": "Send signcert + onboarding.json to NDA team. Private key never leaves NDA."
}
EOF

  cp "$REQ_META" "$approved_bundle/request.yaml"
  cp "$REQ_CSR_PATH" "$approved_bundle/identity.csr.pem"

  # Optional: install under test-network users tree for local ops
  local users_install="${PWD}/${users_root}/${REQ_IDENTITY_FOLDER}/msp"
  if [[ -d "$(dirname "$users_install")" || -d "${PWD}/${users_root}" ]]; then
    mkdir -p "$(dirname "$users_install")"
    rm -rf "$users_install"
    cp -R "$msp_dir" "$users_install"
    echo "==> Installed MSP at ${users_root}/${REQ_IDENTITY_FOLDER}/msp"
  fi

  rm -rf "$REQ_DIR"

  echo ""
  echo "Accepted: $REQUEST_ID"
  echo "  client_id:    $client_id"
  echo "  bundle:       $approved_bundle"
  echo "  onboarding:   $approved_bundle/onboarding.json"
  if [[ "$REQ_ROLE" == "mirror" ]]; then
    echo ""
    echo "Next: add client_id to ndacheckpoint Initialize mirrorSubmitters[] or AddMirrorSubmitter."
  fi
}

cmd_reject() {
  local request_id="$1"
  shift
  local reason="Rejected by Fabric domain team"
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --reason)
        reason="$2"
        shift 2
        ;;
      *)
        echo "unknown option: $1" >&2
        usage 1
        ;;
    esac
  done

  load_request "$request_id"
  local dest="$CSR_REJECTED/$REQUEST_ID"
  mkdir -p "$dest"
  mv "$REQ_DIR"/* "$dest/"
  rmdir "$REQ_DIR"
  {
    echo "rejected_at: $(date -u +"%Y-%m-%dT%H:%M:%SZ")"
    echo "reason: $reason"
  } >"$dest/rejection.yaml"
  echo "Rejected: $REQUEST_ID -> $dest"
}

main() {
  mkdir -p "$CSR_INBOX" "$CSR_APPROVED" "$CSR_REJECTED"

  local cmd="${1:-}"
  case "$cmd" in
    list | ls) cmd_list ;;
    show) [[ $# -ge 2 ]] || usage 1; cmd_show "$2" ;;
    accept) [[ $# -ge 2 ]] || usage 1; cmd_accept "$2" "${@:3}" ;;
    reject) [[ $# -ge 2 ]] || usage 1; cmd_reject "$2" "${@:3}" ;;
    -h | --help | help | "") usage 0 ;;
    *)
      echo "unknown command: $cmd" >&2
      usage 1
      ;;
  esac
}

main "$@"
