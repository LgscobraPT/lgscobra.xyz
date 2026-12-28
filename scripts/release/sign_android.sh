#!/usr/bin/env bash
# Signs the Android files of a release with the key that every installed copy
# was signed with. Android refuses an update signed with any other.
#
# usage: sign_android.sh <folder with the built .apk files> <folder for the signed ones>
#
# ANDROID_SIGNING holds the key: base64 of a .tar.gz with key.properties and
# upload-keystore.jks. On GitHub it is the repository secret of that name.
set -euo pipefail

# Of the certificate, which is in every .apk and no secret.
certificate=5cc801cf54eb2f6842bf59d3dcaa96874109ed36aa916ce3484bdf4b2a901f2a

built=$1
signed=$2
tools=$(find "$ANDROID_HOME/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -1)
version=$(python3 "$(dirname "$0")/../pubspec_version.py" "$(dirname "$0")/../../pubspec.yaml")

key=$(mktemp -d)
trap 'rm -rf "$key"' EXIT
if ! tr -d '[:space:]' <<<"${ANDROID_SIGNING:?}" | base64 -d 2>/dev/null | tar -xz -C "$key" 2>/dev/null ||
  [[ ! -s $key/key.properties || ! -s $key/upload-keystore.jks ]]; then
  echo "ANDROID_SIGNING is not complete. Paste the whole text of github-secret.txt again." >&2
  exit 1
fi
property() { sed -n "s/^$1=//p" "$key/key.properties" | tr -d '\r'; }
property storePassword >"$key/store"
property keyPassword >"$key/key"

mkdir -p "$signed"
while read -r abi name; do
  "$tools/apksigner" sign --ks "$key/upload-keystore.jks" --ks-key-alias "$(property keyAlias)" \
    --ks-pass "file:$key/store" --key-pass "file:$key/key" \
    --out "$signed/$name" "$built/app-$abi-release.apk"
  rm -f "$signed/$name.idsig"
  "$tools/apksigner" verify --print-certs "$signed/$name" | grep -q "certificate SHA-256 digest: $certificate"
  "$tools/aapt2" dump badging "$signed/$name" >"$key/badging"
  grep -q "versionName='${version%%+*}'" "$key/badging"
  echo "$name is signed, version ${version%%+*}"
done <<'EOF'
arm64-v8a lgscobra-android.apk
armeabi-v7a lgscobra-android-older-phones.apk
EOF
