#!/bin/zsh
# Creates a self-signed certificate for signing RePlace. releases and stores it in the keychain.
#
# Run this once per developer. An ad-hoc signature changes with every build, so macOS treats each
# release as a new app and asks for permissions again. With this certificate the identity stays
# the same. The certificate contains only the name below. The private key stays in the keychain;
# never add it to the repository.
set -euo pipefail

NAME="${SIGNING_NAME:-RePlace Release Signing}"
KEYCHAIN="${SIGNING_KEYCHAIN:-$HOME/Library/Keychains/login.keychain-db}"

if security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; then
    echo "The certificate \"$NAME\" already exists. Nothing to do."
    exit 0
fi

umask 077
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

cat > "$WORK/cert.conf" <<CONF
[req]
distinguished_name = name
x509_extensions = usage
prompt = no
[name]
CN = $NAME
[usage]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CONF

PASSWORD=$(/usr/bin/openssl rand -hex 24)
/usr/bin/openssl req -x509 -newkey rsa:2048 -sha256 -nodes -days 7300 -config "$WORK/cert.conf" \
    -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -name "$NAME" \
    -out "$WORK/identity.p12" -passout "pass:$PASSWORD"
security import "$WORK/identity.p12" -k "$KEYCHAIN" -P "$PASSWORD" -T /usr/bin/codesign >/dev/null

echo "Created \"$NAME\". Keep a backup: in Keychain Access, export it as a .p12 file and store it"
echo "somewhere safe outside this repository. Without it, the next release has a new identity."
