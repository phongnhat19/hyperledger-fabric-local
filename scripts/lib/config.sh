#!/usr/bin/env bash
# Shared helpers for hyperledger-fabric-local scripts.

_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

hyperledger_fabric_root() {
  if [[ -n "${HYPERLEDGER_FABRIC_ROOT:-}" ]]; then
    echo "$HYPERLEDGER_FABRIC_ROOT"
    return
  fi
  cd "$_LIB_DIR/../.." && pwd
}

fabric_samples_dir() {
  echo "$(hyperledger_fabric_root)/fabric-samples"
}

test_network_dir() {
  echo "$(fabric_samples_dir)/test-network"
}

fabric_bin_dir() {
  echo "$(fabric_samples_dir)/bin"
}

ensure_fabric_bin_on_path() {
  local bin_dir
  bin_dir="$(fabric_bin_dir)"
  if [[ -d "$bin_dir" ]]; then
    case ":$PATH:" in
      *":$bin_dir:"*) ;;
      *) export PATH="$bin_dir:$PATH" ;;
    esac
  fi
}

require_network_up() {
  local tn
  tn="$(test_network_dir)"
  if [[ ! -d "$tn/organizations/fabric-ca/org1" ]]; then
    echo "Fabric network not found at $tn" >&2
    echo "Run ./scripts/bootstrap.sh && ./scripts/up.sh first." >&2
    return 1
  fi
}

# Stock test-network org metadata (org1 / org2).
peer_field() {
  local org="$1" field="$2"
  case "$org:$field" in
    org1:msp_id) echo "Org1MSP" ;;
    org1:endpoint) echo "localhost:7051" ;;
    org1:tls_hostname) echo "peer0.org1.example.com" ;;
    org2:msp_id) echo "Org2MSP" ;;
    org2:endpoint) echo "localhost:9051" ;;
    org2:tls_hostname) echo "peer0.org2.example.com" ;;
    *) echo "unknown org field: $org.$field" >&2; return 1 ;;
  esac
}

ca_field() {
  local org="$1" field="$2"
  case "$org:$field" in
    org1:caname) echo "ca-org1" ;;
    org1:enroll_url) echo "https://localhost:7054" ;;
    org1:admin_home) echo "organizations/peerOrganizations/org1.example.com" ;;
    org1:tls_cert) echo "organizations/fabric-ca/org1/ca-cert.pem" ;;
    org1:users_root) echo "organizations/peerOrganizations/org1.example.com/users" ;;
    org2:caname) echo "ca-org2" ;;
    org2:enroll_url) echo "https://localhost:8054" ;;
    org2:admin_home) echo "organizations/peerOrganizations/org2.example.com" ;;
    org2:tls_cert) echo "organizations/fabric-ca/org2/ca-cert.pem" ;;
    org2:users_root) echo "organizations/peerOrganizations/org2.example.com/users" ;;
    *) echo "unknown org field: $org.$field" >&2; return 1 ;;
  esac
}

client_id_from_cert() {
  openssl x509 -in "$1" -outform DER 2>/dev/null | openssl dgst -sha256 2>/dev/null | awk '{print $1}'
}
