"""ES256 client secret for Apple Ads OAuth, signed with the openssl CLI.

Standard library only: openssl signs, this module turns its DER signature into
the raw r||s form that JWT needs.
"""
import base64
import json
import subprocess
import tempfile
import time

AUDIENCE = "https://appleid.apple.com"
MAX_LIFETIME = 180 * 86400


def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def der_to_raw(der: bytes, size: int = 32) -> bytes:
    """ECDSA-Sig-Value ::= SEQUENCE { r INTEGER, s INTEGER } -> r||s."""
    if der[0] != 0x30:
        raise ValueError("not a DER sequence")
    i = 2 if der[1] < 0x80 else 2 + (der[1] & 0x7F)
    out = b""
    for _ in range(2):
        if der[i] != 0x02:
            raise ValueError("expected INTEGER")
        length = der[i + 1]
        value = der[i + 2:i + 2 + length].lstrip(b"\x00")
        if len(value) > size:
            raise ValueError("integer too long")
        out += value.rjust(size, b"\x00")
        i += 2 + length
    return out


def client_secret(private_key_pem: str, client_id: str, team_id: str, key_id: str,
                  now: int | None = None, lifetime: int = 86400) -> str:
    now = int(time.time()) if now is None else now
    lifetime = min(lifetime, MAX_LIFETIME - 60)
    header = {"alg": "ES256", "kid": key_id}
    payload = {"sub": client_id, "iss": team_id, "aud": AUDIENCE, "iat": now, "exp": now + lifetime}
    signing_input = f"{b64url(json.dumps(header, separators=(',', ':')).encode())}." \
                    f"{b64url(json.dumps(payload, separators=(',', ':')).encode())}"
    with tempfile.NamedTemporaryFile("w", suffix=".pem") as key:
        key.write(private_key_pem)
        key.flush()
        der = subprocess.run(["openssl", "dgst", "-sha256", "-sign", key.name],
                             input=signing_input.encode(), capture_output=True, check=True).stdout
    return f"{signing_input}.{b64url(der_to_raw(der))}"
