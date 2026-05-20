#!/usr/bin/env python3
"""Enroll a pre-generated CSR via the Fabric CA REST API."""

from __future__ import annotations

import argparse
import base64
import json
import ssl
import sys
import urllib.error
import urllib.request
from pathlib import Path


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--url", required=True, help="CA base URL, e.g. https://localhost:7054")
    parser.add_argument("--caname", required=True)
    parser.add_argument("--enroll-id", required=True)
    parser.add_argument("--secret", required=True)
    parser.add_argument("--csr", required=True, type=Path)
    parser.add_argument("--tls-cert", required=True, type=Path)
    parser.add_argument("--msp-dir", required=True, type=Path)
    args = parser.parse_args()

    csr_pem = args.csr.read_text(encoding="utf-8")
    payload = json.dumps({"caname": args.caname, "certificate_request": csr_pem}).encode()
    enroll_url = args.url.rstrip("/") + "/api/v1/enroll"

    req = urllib.request.Request(enroll_url, data=payload, method="POST")
    req.add_header("Content-Type", "application/json")
    creds = base64.b64encode(f"{args.enroll_id}:{args.secret}".encode()).decode()
    req.add_header("Authorization", f"Basic {creds}")
    ctx = ssl.create_default_context(cafile=str(args.tls_cert))

    try:
        with urllib.request.urlopen(req, context=ctx) as resp:
            data = json.loads(resp.read().decode())
    except urllib.error.HTTPError as exc:
        body = exc.read().decode()
        try:
            err = json.loads(body)
            msgs = "; ".join(item.get("message", "") for item in err.get("errors", []))
        except json.JSONDecodeError:
            msgs = body
        print(f"enroll failed ({exc.code}): {msgs}", file=sys.stderr)
        return 1

    if data.get("errors"):
        msgs = "; ".join(item.get("message", "") for item in data["errors"])
        print(f"enroll failed: {msgs}", file=sys.stderr)
        return 1

    result = data["result"]
    cert_pem = base64.b64decode(result["Cert"])

    signcerts = args.msp_dir / "signcerts"
    cacerts = args.msp_dir / "cacerts"
    signcerts.mkdir(parents=True, exist_ok=True)
    cacerts.mkdir(parents=True, exist_ok=True)
    (signcerts / "cert.pem").write_bytes(cert_pem)

    server_info = result.get("ServerInfo") or {}
    ca_chain = server_info.get("CAChain")
    if ca_chain:
        (cacerts / "ca.pem").write_bytes(base64.b64decode(ca_chain))

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
