#!/usr/bin/env bash
# Stable signing key of the Android alpha APK (#3159). Lives only on the maintainer's Mac:
# keystore in ~/.girocrab-signing/, password in the login keychain, nothing in the repo or in CI.
#
#   signing.sh init      create key + keystore once (refuses to overwrite)
#   signing.sh info      SHA-256 fingerprint of the key (for the release notes)
#   signing.sh build     build the signed APK to dist/GiroCrab-Android-alpha.apk (used by notarize.sh --android)
#
# BACK UP ~/.girocrab-signing/ AND the keychain item: without the key no installed alpha can be updated again.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DIR="${GIROCRAB_ANDROID_SIGNING_DIR:-$HOME/.girocrab-signing}"
KEYSTORE="$DIR/android-release.jks"
SERVICE="girocrab-android-keystore"
ALIAS="girocrab"

password() { security find-generic-password -s "$SERVICE" -a "$ALIAS" -w 2>/dev/null; }

case "${1:-}" in
  init)
    [ ! -e "$KEYSTORE" ] || { echo "error: $KEYSTORE exists; refusing to overwrite the signing key" >&2; exit 1; }
    mkdir -p "$DIR" && chmod 700 "$DIR"
    pw="$(openssl rand -base64 24 | tr -d '/+=\n')"
    security add-generic-password -s "$SERVICE" -a "$ALIAS" -w "$pw" -T /usr/bin/security
    keytool -genkeypair -keystore "$KEYSTORE" -storetype PKCS12 -storepass "$pw" -keypass "$pw" \
      -alias "$ALIAS" -keyalg RSA -keysize 4096 -validity 36500 -dname "CN=GiroCrab Android, O=GiroCrab"
    chmod 600 "$KEYSTORE"
    echo "==> Key created: $KEYSTORE (password in keychain item '$SERVICE'). Back both up."
    ;;
  info)
    keytool -list -v -keystore "$KEYSTORE" -storepass "$(password)" -alias "$ALIAS" | grep -E 'SHA256:|Gültig|Valid'
    ;;
  build)
    [ -f "$KEYSTORE" ] || { echo "error: no keystore; run: GiroCrabAndroid/scripts/signing.sh init" >&2; exit 1; }
    "$ROOT/GiroCrabAndroid/scripts/build-rust-android.sh"
    (cd "$ROOT/GiroCrabAndroid" && GIROCRAB_ANDROID_KEYSTORE="$KEYSTORE" GIROCRAB_ANDROID_KEYSTORE_PASSWORD="$(password)" \
      gradle assembleDebug --console=plain -q)
    mkdir -p "$ROOT/dist"
    cp "$(ls "$ROOT"/GiroCrabAndroid/app/build/outputs/apk/debug/*.apk | head -1)" "$ROOT/dist/GiroCrab-Android-alpha.apk"
    echo "==> Signed with: $(keytool -printcert -jarfile "$ROOT/dist/GiroCrab-Android-alpha.apk" | grep 'SHA256:')"
    ;;
  *) echo "usage: $0 init|info|build" >&2; exit 2 ;;
esac
