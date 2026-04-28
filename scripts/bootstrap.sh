#!/usr/bin/env bash
# Download Hyperledger Fabric install script, pull Docker images, clone fabric-samples,
# and unpack peer/orderer/config binaries into fabric-samples/ (per Fabric docs).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

if [[ -f .env ]]; then
  # shellcheck disable=SC1091
  set -a && source .env && set +a
fi

FABRIC_VERSION="${FABRIC_VERSION:-2.5.15}"
CA_VERSION="${CA_VERSION:-1.5.17}"

INSTALL_URL="https://raw.githubusercontent.com/hyperledger/fabric/main/scripts/install-fabric.sh"

echo "==> Downloading install-fabric.sh"
curl -sSLO "$INSTALL_URL"
chmod +x install-fabric.sh

echo "==> Running install-fabric.sh (fabric ${FABRIC_VERSION}, ca ${CA_VERSION}): samples + binary + docker"
./install-fabric.sh -f "$FABRIC_VERSION" -c "$CA_VERSION" samples binary docker

echo "==> Done. fabric-samples/ is under: $ROOT/fabric-samples"
echo "    Next: ./scripts/up.sh"
