"""Create the local device certificate, pairing token and first-boot Wi-Fi configuration."""
from datetime import datetime, timedelta, timezone
from pathlib import Path
from getpass import getpass
import json
import os
import secrets
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.x509.oid import NameOID

dest = Path(__file__).resolve().parents[1] / "meter_link_local"
dest.mkdir(exist_ok=True)
keyfile, certfile = dest / "server.key", dest / "server.crt"
if keyfile.exists() != certfile.exists():
    raise SystemExit("Incomplete key pair. Restore the original key and certificate.")
if not keyfile.exists():
    key = ec.generate_private_key(ec.SECP256R1())
    name = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "frequency-meter.local")])
    now = datetime.now(timezone.utc)
    cert = (x509.CertificateBuilder().subject_name(name).issuer_name(name)
            .public_key(key.public_key()).serial_number(x509.random_serial_number())
            .not_valid_before(now - timedelta(days=1)).not_valid_after(now + timedelta(days=3650))
            .add_extension(x509.SubjectAlternativeName([x509.DNSName("frequency-meter.local")]), False)
            .sign(key, hashes.SHA256()))
    keyfile.write_bytes(key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8,
                                          serialization.NoEncryption()))
    certfile.write_bytes(cert.public_bytes(serialization.Encoding.PEM))
pair = dest / "pair.h"
if not pair.exists():
    pair.write_text('#define FM_TOKEN "' + secrets.token_hex(24) + '"\n', encoding="ascii")
wifi = dest / "initial_wifi.h"
if not wifi.exists():
    ssid = os.environ.get("FM_INITIAL_SSID", "jsj54")
    password = os.environ.get("FM_INITIAL_PSK") or getpass("Initial hotspot password: ")
    if not 1 <= len(ssid.encode()) <= 32 or not 8 <= len(password.encode()) <= 63:
        raise SystemExit("Invalid SSID or WPA passphrase length")
    def literal(value):
        return '"' + ''.join('\\x%02x' % b for b in value.encode()) + '"'
    wifi.write_text("#define FM_SSID " + literal(ssid) + "\n#define FM_PSK " + literal(password) + "\n")
print("Local meter pairing material ready.")
