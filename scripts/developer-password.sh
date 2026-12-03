#!/bin/bash
# Sets the Developer mode password: ./scripts/developer-password.sh
# Asks for the password without showing it and prints the salt and hash to paste into
# Sources/NotchIsland/DeveloperMode.swift. Only the hash is stored in the code, never the password.
# The hash is public (the repo is open source), so use a long passphrase of 4+ random words.
set -euo pipefail
read -r -s -p "New Developer mode password: " PW; echo
read -r -s -p "Again: " PW2; echo
[ "$PW" = "$PW2" ] || { echo "The passwords didn't match." >&2; exit 1; }
[ ${#PW} -ge 12 ] || echo "Tip: longer is safer, since the hash is public. A few random words works well." >&2
printf '%s' "$PW" | /usr/bin/python3 -I -c '
import hashlib, os, sys
pw = sys.stdin.read().strip().encode()
salt = os.urandom(16)
h = hashlib.pbkdf2_hmac("sha256", pw, salt, 310000, 32)
print(f"    static let passwordSalt = \"{salt.hex()}\"")
print(f"    static let passwordHash = \"{h.hex()}\"")
'
