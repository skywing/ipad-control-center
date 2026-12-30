#!/usr/bin/env python3
"""Reject certificate and key resources in a built app before distribution."""
import re
import sys
from pathlib import Path

SENSITIVE = {
    ".pem", ".cer", ".crt", ".der", ".key", ".p8", ".p12", ".pfx",
    ".p7b", ".p7c", ".ca-bundle", ".certsigningrequest", ".keychain", ".keychain-db",
}
# A complete PEM block, not the literal delimiter in Companion's PEM parser.
PEM = re.compile(
    rb"-----BEGIN (CERTIFICATE|[A-Z0-9 ]*PRIVATE KEY)-----\s+"
    rb"[A-Za-z0-9+/=\r\n\t ]+-----END \1-----"
)


def verify(app):
    if not app.is_dir() or app.suffix != ".app":
        sys.exit(f"Missing app bundle: {app}")
    for path in app.rglob("*"):
        if path.suffix.lower() in SENSITIVE:
            sys.exit(f"Blocked sensitive resource: {path.relative_to(app)}")
        if path.is_file() and PEM.search(path.read_bytes()):
            sys.exit(f"Blocked embedded PEM material: {path.relative_to(app)}")
    print(f"Verified certificate and key exclusions for {app.name}")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit("Usage: verify-bundle.py APP [APP ...]")
    for name in sys.argv[1:]:
        verify(Path(name))
