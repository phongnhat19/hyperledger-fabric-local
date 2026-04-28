#!/usr/bin/env bash
# Tear down the Fabric test network and remove volumes (network.sh down).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TN="$ROOT/fabric-samples/test-network"

if [[ ! -f "$TN/network.sh" ]]; then
  echo "fabric-samples not found; nothing to stop." >&2
  exit 0
fi

cd "$TN"
exec ./network.sh down
