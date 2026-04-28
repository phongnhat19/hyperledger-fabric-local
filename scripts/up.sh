#!/usr/bin/env bash
# Bring up the official Fabric test network: CAs, peers, orderer, channel (Docker Compose under the hood).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TN="$ROOT/fabric-samples/test-network"

if [[ ! -f "$TN/network.sh" ]]; then
  echo "fabric-samples not found. Run ./scripts/bootstrap.sh first." >&2
  exit 1
fi

if [[ -f "$ROOT/.env" ]]; then
  # shellcheck disable=SC1091
  set -a && source "$ROOT/.env" && set +a
fi

CHANNEL_NAME="${CHANNEL_NAME:-fabric-local}"

cd "$TN"
exec ./network.sh up createChannel -c "$CHANNEL_NAME" -ca
