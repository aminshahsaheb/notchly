#!/bin/bash
# One-time setup: creates a self-signed code-signing certificate and stores it as GitHub secrets, so every
# release is signed by the SAME identity.
#
# Why: without it each build is signed ad hoc, and macOS treats every update as a brand new app, so the
# permissions you granted (Automation, Accessibility) stop working after each update. With one stable
# identity the permissions survive updates, and the updater can check that an update comes from the same signer.
#
# Usage:  ./Scripts/make-signing-cert.sh            (uses the repo of this folder)
#         ./Scripts/make-signing-cert.sh owner/repo
set -euo pipefail

if ! command -v gh >/dev/null 2>&1; then
  echo "This needs the GitHub CLI (gh), signed in: https://cli.github.com"
  exit 1
fi
REPO="${1:-$(gh repo view --json nameWithOwner -q .nameWithOwner)}"
NAME="Notchly Self-Signed"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
PASS="$(/usr/bin/openssl rand -hex 16)"

cat > "${WORK}/openssl.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = ${NAME}
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF

/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -config "${WORK}/openssl.cnf" -keyout "${WORK}/key.pem" -out "${WORK}/cert.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey "${WORK}/key.pem" -in "${WORK}/cert.pem" \
  -name "${NAME}" -out "${WORK}/cert.p12" -passout "pass:${PASS}"

base64 < "${WORK}/cert.p12" | tr -d '\n' | gh secret set SIGNING_CERT_P12 --repo "${REPO}"
printf '%s' "${PASS}" | gh secret set SIGNING_CERT_PASSWORD --repo "${REPO}"

# A private copy, so the same identity can be restored if the secrets are ever lost.
mkdir -p "${HOME}/.notchly"
cp "${WORK}/cert.p12" "${HOME}/.notchly/signing.p12"
printf '%s' "${PASS}" > "${HOME}/.notchly/signing.pass"
chmod 600 "${HOME}/.notchly/signing.p12" "${HOME}/.notchly/signing.pass"

echo "Done. The certificate \"${NAME}\" is stored as secrets of ${REPO}."
echo "The next release (Scripts/release.sh) is signed with it. Grant the permissions once after that update:"
echo "from then on they survive every update."
echo "A private backup is in ${HOME}/.notchly (keep it, never commit it)."
