#!/usr/bin/env python3
"""App Store Connect の証明書を一覧／失効する（CI専用メンテナンス）。

- GitHub Secrets 登録済みの ASC API キー（3点）で JWT を作り、
  GET /v1/certificates で一覧、DELETE /v1/certificates/{id} で失効する。
- 依存は Python 標準ライブラリ + openssl コマンドのみ。

必要な環境変数:
  ASC_KEY_ID / ASC_ISSUER_ID / ASC_KEY_CONTENT (.p8 の中身)

使い方:
  python3 manage_certificates.py list
  python3 manage_certificates.py revoke <certificateId> [<certificateId> ...]
"""

import base64
import json
import os
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request

API_BASE = "https://api.appstoreconnect.apple.com"


def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def der_to_raw(der: bytes) -> bytes:
    assert der[0] == 0x30, "not a DER sequence"
    idx = 2
    if der[1] & 0x80:
        idx = 2 + (der[1] & 0x7F)
    parts = []
    for _ in range(2):
        assert der[idx] == 0x02, "not a DER integer"
        length = der[idx + 1]
        value = der[idx + 2 : idx + 2 + length]
        value = value.lstrip(b"\x00")
        parts.append(value.rjust(32, b"\x00"))
        idx += 2 + length
    return parts[0] + parts[1]


def make_jwt(key_id: str, issuer_id: str, key_content: str) -> str:
    now = int(time.time())
    header = {"alg": "ES256", "kid": key_id, "typ": "JWT"}
    payload = {
        "iss": issuer_id,
        "iat": now,
        "exp": now + 600,
        "aud": "appstoreconnect-v1",
    }
    signing_input = (
        b64url(json.dumps(header, separators=(",", ":")).encode())
        + "."
        + b64url(json.dumps(payload, separators=(",", ":")).encode())
    )
    with tempfile.NamedTemporaryFile("w", suffix=".p8", delete=False) as f:
        f.write(key_content)
        key_path = f.name
    try:
        proc = subprocess.run(
            ["openssl", "dgst", "-sha256", "-sign", key_path],
            input=signing_input.encode(),
            capture_output=True,
            check=True,
        )
    finally:
        os.unlink(key_path)
    signature = der_to_raw(proc.stdout)
    return signing_input + "." + b64url(signature)


def api(token: str, method: str, path: str, params: dict | None = None):
    url = API_BASE + path
    if params:
        url += "?" + urllib.parse.urlencode(params)
    req = urllib.request.Request(url, method=method, headers={"Authorization": f"Bearer {token}"})
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            body = resp.read()
            return resp.status, body
    except urllib.error.HTTPError as e:
        return e.code, e.read()


def list_certificates(token: str) -> None:
    status, body = api(token, "GET", "/v1/certificates", {"limit": "200"})
    if status != 200:
        print(f"ERROR: GET /v1/certificates -> HTTP {status}: {body[:500]!r}")
        sys.exit(1)
    data = json.loads(body)
    certs = data.get("data", [])
    print(f"total: {len(certs)}")
    for cert in certs:
        attr = cert.get("attributes", {})
        print(
            "CERT id={id} type={type} name={name!r} display={display!r} "
            "serial={serial} expires={expires}".format(
                id=cert.get("id"),
                type=attr.get("certificateType"),
                name=attr.get("name"),
                display=attr.get("displayName"),
                serial=attr.get("serialNumber"),
                expires=attr.get("expirationDate"),
            )
        )


def revoke_certificates(token: str, ids: list[str]) -> None:
    failed = False
    for cert_id in ids:
        status, body = api(token, "DELETE", f"/v1/certificates/{cert_id}")
        if status in (200, 204):
            print(f"REVOKED id={cert_id} (HTTP {status})")
        else:
            failed = True
            print(f"FAILED id={cert_id} -> HTTP {status}: {body[:300]!r}")
    if failed:
        sys.exit(1)


def main() -> None:
    key_id = os.environ["ASC_KEY_ID"]
    issuer_id = os.environ["ASC_ISSUER_ID"]
    key_content = os.environ["ASC_KEY_CONTENT"]
    token = make_jwt(key_id, issuer_id, key_content)

    mode = sys.argv[1] if len(sys.argv) > 1 else "list"
    if mode == "list":
        list_certificates(token)
    elif mode == "revoke":
        ids = sys.argv[2:]
        if not ids:
            print("ERROR: revoke needs at least one certificate id")
            sys.exit(2)
        revoke_certificates(token, ids)
    else:
        print(f"ERROR: unknown mode {mode!r}")
        sys.exit(2)


if __name__ == "__main__":
    main()
