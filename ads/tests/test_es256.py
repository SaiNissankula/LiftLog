import base64
import json
import subprocess
import tempfile
import unittest
from pathlib import Path

from liftlog_ads import es256


def unb64(s):
    return base64.urlsafe_b64decode(s + "=" * (-len(s) % 4))


def raw_to_der(raw):
    def integer(b):
        b = b.lstrip(b"\x00") or b"\x00"
        if b[0] & 0x80:
            b = b"\x00" + b
        return b"\x02" + bytes([len(b)]) + b
    body = integer(raw[:32]) + integer(raw[32:])
    return b"\x30" + bytes([len(body)]) + body


class ClientSecret(unittest.TestCase):
    def test_signature_verifies_and_claims_match_apple_spec(self):
        with tempfile.TemporaryDirectory() as tmp:
            key, pub = Path(tmp, "k.pem"), Path(tmp, "p.pem")
            subprocess.run(["openssl", "ecparam", "-genkey", "-name", "prime256v1", "-noout", "-out", key], check=True)
            subprocess.run(["openssl", "ec", "-in", key, "-pubout", "-out", pub], check=True, capture_output=True)
            token = es256.client_secret(key.read_text(), "SEARCHADS.c", "SEARCHADS.t", "kid-1", now=1_800_000_000)
            head, payload, sig = token.split(".")
            self.assertEqual(json.loads(unb64(head)), {"alg": "ES256", "kid": "kid-1"})
            claims = json.loads(unb64(payload))
            self.assertEqual((claims["sub"], claims["iss"], claims["aud"]), ("SEARCHADS.c", "SEARCHADS.t", "https://appleid.apple.com"))
            self.assertLess(claims["exp"] - claims["iat"], 180 * 86400)
            raw = unb64(sig)
            self.assertEqual(len(raw), 64)
            sig_file = Path(tmp, "sig.der")
            sig_file.write_bytes(raw_to_der(raw))
            ok = subprocess.run(["openssl", "dgst", "-sha256", "-verify", pub, "-signature", sig_file],
                                input=f"{head}.{payload}".encode(), capture_output=True)
            self.assertEqual(ok.returncode, 0, ok.stdout + ok.stderr)

    def test_der_to_raw_pads_short_integers(self):
        der = bytes([0x30, 0x06, 0x02, 0x01, 0x05, 0x02, 0x01, 0x07])
        self.assertEqual(es256.der_to_raw(der), b"\x00" * 31 + b"\x05" + b"\x00" * 31 + b"\x07")


if __name__ == "__main__":
    unittest.main()
