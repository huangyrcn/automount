#!/usr/bin/env bash
# Create a stable local self-signed Code Signing identity for AutoMount dev builds.
# Usage:  bash scripts/make-local-cert.sh
# Then:   make sign SIGN_IDENTITY="AutoMount Local Code Signing"
set -u

IDENTITY="AutoMount Local Code Signing"
P12_PASS="automount"
LOGIN_KC="$HOME/Library/Keychains/login.keychain-db"

if security find-identity -p codesigning -v 2>/dev/null | grep -qF "$IDENTITY"; then
  echo "Identity already present; nothing to do:"
  security find-identity -p codesigning -v | grep -F "$IDENTITY"
  exit 0
fi

WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT; cd "$WORK"

cat > am.cnf <<'CFG'
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = AutoMount Local Code Signing
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CFG

echo "==> Generating self-signed Code Signing certificate"
openssl req -x509 -newkey rsa:2048 -keyout am.key -out am.crt \
  -days 3650 -nodes -config am.cnf

echo "==> Packaging .p12 (legacy algorithms for Apple compatibility)"
openssl pkcs12 -export -legacy -inkey am.key -in am.crt \
  -out am.p12 -name "$IDENTITY" -passout "pass:$P12_PASS" 2>/dev/null \
|| openssl pkcs12 -export -inkey am.key -in am.crt \
  -out am.p12 -name "$IDENTITY" -passout "pass:$P12_PASS"

echo "==> Importing into login keychain (authorizes codesign to use the key)"
security import am.p12 -k "$LOGIN_KC" -P "$P12_PASS" -T /usr/bin/codesign

echo "==> Trusting the cert for code signing (sudo will prompt for your password)"
sudo security add-trusted-cert -d -r trustRoot -p codeSign \
  -k /Library/Keychains/System.keychain am.crt
