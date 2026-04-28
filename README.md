# Local Hyperledger Fabric (test network)

This directory runs the **official Hyperledger Fabric test network** from [hyperledger/fabric-samples](https://github.com/hyperledger/fabric-samples) using Docker and `network.sh`. The test network is a small permissioned network: ordering service, two orgs with one peer each, optional **Fabric CAs**, and a channel (default **`fabric-local`**).

> **Docs source:** Hyperledger Fabric installation and test-network guidance (see [install.md](https://github.com/hyperledger/fabric/blob/main/docs/source/install.md), [test_network.md](https://github.com/hyperledger/fabric/blob/main/docs/source/test_network.md)). The flow matches `install-fabric.sh` + `fabric-samples/test-network/network.sh` (Context7: `/hyperledger/fabric`).

## Prerequisites

- **Docker** and **Docker Compose** v2 (`docker compose`)
- **Git**, **curl**
- Enough disk/RAM for Fabric containers (see [prereqs](https://github.com/hyperledger/fabric/blob/main/docs/source/prereqs.md))

On Linux, ensure your user can use Docker (`usermod -aG docker "$USER"` and re-login).

## Quick start

From **`docker/fabric`**:

```bash
cp .env.example .env   # optional: tune FABRIC_VERSION / CA_VERSION / CHANNEL_NAME
chmod +x scripts/*.sh
./scripts/bootstrap.sh
./scripts/up.sh
```

- **`bootstrap.sh`** downloads `install-fabric.sh` from the Fabric repo, then runs it with **`samples`**, **`binary`**, and **`docker`** so you get `fabric-samples/`, CLI binaries under `fabric-samples/bin`, config under `fabric-samples/config`, and Hyperledger Docker images tagged for the test network.
- **`up.sh`** runs `fabric-samples/test-network/network.sh up createChannel -c <channel> -ca`, which brings up CAs (if needed), generates org material, starts peers/orderer via **Docker Compose**, and creates/joins the channel.

Tear down:

```bash
./scripts/down.sh
```

## Ports (typical)

| Port  | Service |
|-------|---------|
| 7050  | Orderer |
| 7051  | Org1 peer (`peer0.org1`) |
| 9051  | Org2 peer (`peer0.org2`) |
| 7054  | Org1 CA (when using `-ca`) |
| 8054  | Org2 CA (when using `-ca`) |
| 9054  | Orderer CA (when using `-ca`) |

## `docker-compose.yml` in this folder

[`docker-compose.yml`](docker-compose.yml) **includes** the same compose fragments as the test network (`compose-ca.yaml`, `compose-test-net.yaml`, `docker-compose-test-net.yaml`). It is a **reference** for advanced use; **first-time startup and channel creation should use `./scripts/up.sh`**, which runs the full `network.sh` workflow (artifacts, enrollments, channel tx).

If you invoke `docker compose` here manually, ensure `fabric-samples/` exists and that org/crypto state matches what the containers expect (normally after a successful `./scripts/up.sh`).

## Connecting `fabric-relayer`

Use **gateway** mode with:

- **`fabric.gateway.peer_endpoint`**: e.g. `localhost:7051` (Org1 peer gRPC; Fabric Gateway typically uses the same endpoint as peer CLI — align with your Gateway client; test network peers expose **7051** / **9051**).
- **TLS**: PEM paths under `fabric-samples/test-network/organizations/` (see Org1 peer TLS CA cert in the test-network tree after `up.sh`).
- **`fabric.channel_name`**: same as `CHANNEL_NAME` (default `fabric-local`).
- **`fabric.gateway.msp_id`**, **`cert_path`**, **`key_path`**: use an enrolled user under `organizations/peerOrganizations/org1.example.com/users/...` as required by Fabric Gateway.

Exact paths change with each `network.sh` run; inspect `fabric-samples/test-network/organizations/` after `./scripts/up.sh`.

## Troubleshooting

- **Binary / image mismatch:** `network.sh` checks `peer version` vs `hyperledger/fabric-peer` images; re-run `bootstrap.sh` with matching `FABRIC_VERSION` / `CA_VERSION` from [Fabric releases](https://github.com/hyperledger/fabric/releases).
- **Ports in use:** stop other stacks or change port mappings in `fabric-samples/test-network/compose/` (advanced).

## License

Compose file headers in `fabric-samples` are **Apache-2.0** (IBM / Hyperledger).
