#!/bin/zsh
# Creates a self-signed code-signing certificate "MacExplorer Local Signing" in your login
# keychain. With it, rebuilt apps keep the same code signature, so macOS keeps privacy
# permissions (Full Disk Access, Desktop/Documents/Downloads, Local Network) instead of asking
# again after every build. Run once; macOS may ask for your keychain password.
set -euo pipefail
NAME="MacExplorer Local Signing"
if security find-identity -p codesigning | /usr/bin/grep -q "$NAME"; then
  echo "✓ '$NAME' already exists"
  exit 0
fi
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
basicConstraints = critical, CA:false
CNF
PASS=$(/usr/bin/openssl rand -hex 16)
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$TMP/cert.cnf" \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "$NAME" \
  -out "$TMP/identity.p12" -passout "pass:$PASS" 2>/dev/null
security import "$TMP/identity.p12" -k ~/Library/Keychains/login.keychain-db -P "$PASS" -T /usr/bin/codesign
echo "✓ Created '$NAME'. Rebuild with: make build"
