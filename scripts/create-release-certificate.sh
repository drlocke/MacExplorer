#!/bin/zsh
# Creates the self-signed "MacExplorer Release Signing" certificate that the release workflow uses
# while the project has no Apple Developer ID (docs/RELEASING.md, "Signing without a Developer ID").
#
#   scripts/create-release-certificate.sh [output directory]     (default: build/release-certificate)
#
# It writes the certificate with its private key as a password-protected .p12, the password and the
# base64 text for the MACOS_CERTIFICATE secret. Nothing goes into a keychain. Every release signed
# with the same certificate keeps the same code-signing requirement, so macOS keeps the privacy
# permissions users granted (Full Disk Access, Desktop, Documents, Downloads) across updates.
# Store the .p12 and its password in your password manager, add the two secrets, then delete the
# directory: a new certificate makes every user grant those permissions again.
set -euo pipefail
NAME="MacExplorer Release Signing"
ROOT=${0:A:h:h}
OUT=${1:-$ROOT/build/release-certificate}

if [[ -e "$OUT/MacExplorer-Release-Signing.p12" ]]; then
  echo "✗ $OUT/MacExplorer-Release-Signing.p12 already exists; keep using it, or move it away first"
  exit 1
fi
mkdir -p "$OUT"
chmod 700 "$OUT"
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
subjectKeyIdentifier = hash
CNF

umask 077
PASS=$(/usr/bin/openssl rand -hex 24)
# 20 years: macOS does not check the expiry of a self-signed signature, but tools such as codesign
# refuse to sign with an expired certificate.
/usr/bin/openssl req -x509 -newkey rsa:3072 -nodes -days 7300 -config "$TMP/cert.cnf" \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
# The legacy algorithms keep the .p12 importable by macOS' security tool.
/usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "$NAME" \
  -out "$OUT/MacExplorer-Release-Signing.p12" -passout "pass:$PASS" \
  -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1 2>/dev/null
printf '%s\n' "$PASS" > "$OUT/password.txt"
base64 -i "$OUT/MacExplorer-Release-Signing.p12" > "$OUT/MACOS_CERTIFICATE.txt"
FINGERPRINT=$(/usr/bin/openssl x509 -in "$TMP/cert.pem" -noout -fingerprint -sha256 | cut -d= -f2)

cat <<EOF
✓ Created "$NAME" in $OUT
  SHA-256 fingerprint: $FINGERPRINT

Next steps (GitHub ▸ Settings ▸ Secrets and variables ▸ Actions ▸ New repository secret):
  1. MACOS_CERTIFICATE           pbcopy < "$OUT/MACOS_CERTIFICATE.txt"
  2. MACOS_CERTIFICATE_PASSWORD  tr -d '\\n' < "$OUT/password.txt" | pbcopy
  3. Store MacExplorer-Release-Signing.p12 and the password in your password manager.
  4. rm -rf "$OUT"
EOF
