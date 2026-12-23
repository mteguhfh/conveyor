#!/usr/bin/env bash
#
# Creates a local self-signed "Conveyor Dev" identity in your login keychain.
#
# Why: an ad-hoc signed app gets a new code identity on every build, so macOS
# asks for Accessibility permission again after each rebuild. A self-signed
# certificate gives the app a stable identity, and the permission sticks.
#
# Run once:
#   ./scripts/dev-signing.sh
#
# Then always package with that identity:
#   SIGN_ID="Conveyor Dev" ./scripts/package.sh
#
# The certificate is local to this Mac, trusted only by what you tell to trust
# it, and good for ten years. Delete it in Keychain Access when you are done.
#
set -euo pipefail

NAME="Conveyor Dev"

if security find-certificate -c "$NAME" >/dev/null 2>&1; then
    echo "Identity \"$NAME\" already exists."
else
    WORK="$(mktemp -d)"
    trap 'rm -rf "$WORK"' EXIT

    openssl req -x509 -newkey rsa:2048 -sha256 -days 3650 -nodes \
        -keyout "$WORK/key.pem" -out "$WORK/cert.pem" \
        -subj "/CN=$NAME/O=Conveyor/C=ID" \
        -addext "basicConstraints=critical,CA:false" \
        -addext "keyUsage=critical,digitalSignature" \
        -addext "extendedKeyUsage=critical,codeSigning" >/dev/null 2>&1

    # Apple's importer only understands the legacy PKCS#12 MAC, so pin SHA-1.
    openssl pkcs12 -export \
        -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
        -out "$WORK/identity.p12" -name "$NAME" \
        -passout pass:conveyor \
        -macalg sha1 -certpbe PBE-SHA1-3DES -keypbe PBE-SHA1-3DES >/dev/null 2>&1

    security import "$WORK/identity.p12" \
        -k "$HOME/Library/Keychains/login.keychain-db" \
        -P conveyor \
        -T /usr/bin/codesign -T /usr/bin/security

    echo "Created identity \"$NAME\"."
fi

HASH="$(security find-certificate -c "$NAME" -Z 2>/dev/null | awk '/SHA-1 hash:/ {print $3; exit}')"

if [ -z "$HASH" ]; then
    echo "Could not read the certificate hash." >&2
    exit 1
fi

echo
echo "Use it like this:"
echo "  SIGN_ID=\"$HASH\" ./scripts/package.sh"
echo
echo "Keychain Access will ask once whether codesign may use the key. Choose Always Allow."
