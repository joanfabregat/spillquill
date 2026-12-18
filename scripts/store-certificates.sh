#!/bin/bash
# Makes the key for the App Store certificates and stores them in the "release" environment's GitHub secrets, without the
# key ever leaving this Mac in the clear or being shown.
#   1. Run it. It writes ~/Downloads/spillquill-app-store.certSigningRequest and waits.
#   2. In the Apple developer account, create an "Apple Distribution" and a "Mac Installer Distribution"
#      certificate from that request, and download both into ~/Downloads.
#   3. It finds them, puts the key and both certificates into one file locked with a random password, stores
#      both as APP_STORE_P12 and APP_STORE_P12_PASSWORD, and deletes the key and the request.
# A lost key is no loss: revoke the two certificates and run this again.
set -euo pipefail
repo="joanfabregat/spillquill"
downloads="$HOME/Downloads"
csr="$downloads/spillquill-app-store.certSigningRequest"
work="$(mktemp -d)"
trap 'rm -rf "$work"; rm -f "$csr"' EXIT
umask 077

gh auth status >/dev/null 2>&1 || { echo "gh is not signed in" >&2; exit 1; }
openssl genrsa -out "$work/key.pem" 2048 2>/dev/null
openssl req -new -key "$work/key.pem" -out "$csr" -subj "/CN=SpillQuill App Store/C=US"
chmod 644 "$csr"
modulus="$(openssl rsa -in "$work/key.pem" -noout -modulus 2>/dev/null)"
echo "Wrote $csr"
echo "Waiting for the two certificates made from it in $downloads (Ctrl-C to stop)…"

# A certificate in Downloads belongs to this request when its public key matches the key.
find_cert() { # <name in the certificate's subject>
    local file
    for file in "$downloads"/*.cer; do
        [[ -f "$file" && "$file" -nt "$csr" ]] || continue
        openssl x509 -inform der -in "$file" -noout -subject 2>/dev/null | grep -q "$1" || continue
        [[ "$(openssl x509 -inform der -in "$file" -noout -modulus)" == "$modulus" ]] || continue
        echo "$file"
        return
    done
}
while :; do
    distribution="$(find_cert "Apple Distribution")"
    installer="$(find_cert "Installer")"
    [[ -n "$distribution" && -n "$installer" ]] && break
    sleep 3
done
echo "Found $(basename "$distribution") and $(basename "$installer")"

openssl x509 -inform der -in "$distribution" -out "$work/distribution.pem"
openssl x509 -inform der -in "$installer" -out "$work/installer.pem"
cat "$work/distribution.pem" "$work/installer.pem" >"$work/certificates.pem"
password="$(openssl rand -base64 32)"
# The older encryption, which the keychain on GitHub's Macs reads.
openssl pkcs12 -export -inkey "$work/key.pem" -in "$work/certificates.pem" -out "$work/store.p12" \
    -passout fd:3 -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1 3<<<"$password"
base64 -i "$work/store.p12" | gh secret set APP_STORE_P12 --env release -R "$repo"
printf '%s' "$password" | gh secret set APP_STORE_P12_PASSWORD --env release -R "$repo"
rm -f "$distribution" "$installer"
echo "Stored APP_STORE_P12 and APP_STORE_P12_PASSWORD in the release environment of $repo. The key is deleted from this Mac."
