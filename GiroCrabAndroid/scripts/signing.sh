#!/usr/bin/env bash
# Stable signing key of the Android alpha APK (#3159). Lives only on the maintainer's Mac:
# keystore in ~/.girocrab-signing/, password in the login keychain, nothing in the repo or in CI.
#
#   signing.sh init      create key + keystore once (refuses to overwrite)
#   signing.sh info      SHA-256 fingerprint of the key (for the release notes)
#   signing.sh build [<tag|X.Y.Z>]  build the signed APK to dist/GiroCrab-Android-alpha.apk (used by notarize.sh --android);
#                        the version (default: Cargo.toml) becomes versionName, see version_code
#   signing.sh version <tag|X.Y.Z>  print "<versionName> <versionCode>"
#
# A fresh `init` (new Mac, lost keychain item) changes the fingerprint: then also update the SHA-256 in the
# release notes (.github/workflows/release.yml, "Android-Signatur") and tell users (they must reinstall once).
# The keystore password reaches keytool/gradle as an argument or env variable (briefly visible in `ps`):
# acceptable on the single-user maintainer Mac.
#
# BACK UP ~/.girocrab-signing/ AND the keychain item: without the key no installed alpha can be updated again.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DIR="${GIROCRAB_ANDROID_SIGNING_DIR:-$HOME/.girocrab-signing}"
KEYSTORE="$DIR/android-release.jks"
SERVICE="girocrab-android-keystore"
ALIAS="girocrab"

# apksigner reads v2 signatures (minSdk 26 has no v1/JAR signature, keytool -jarfile would show nothing).
apksigner() {
  local sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}" tool
  tool="$(command -v apksigner || ls -d "$sdk"/build-tools/*/apksigner 2>/dev/null | sort -V | tail -1)"
  [ -n "$tool" ] || { echo "error: apksigner not found (install Android build-tools, set ANDROID_HOME)" >&2; return 1; }
  "$tool" "$@"
}

# versionCode rises with every release so Android and update checkers see a newer app:
# (major*10000 + minor*100 + patch) * 100 + slot; slot: stable 99, -beta.N N (max 98), -nightly.* 0.
version_code() {
  local v="${1#v}" core pre slot=99 maj min pat
  core="${v%%-*}"; pre=""; [ "$core" != "$v" ] && pre="${v#*-}"
  [[ "$core" =~ ^([0-9]+)\.([0-9]+)\.([0-9]+)$ ]] || { echo "error: '$1' is not X.Y.Z[-beta.N|-nightly.*]" >&2; return 1; }
  maj="${BASH_REMATCH[1]}"; min="${BASH_REMATCH[2]}"; pat="${BASH_REMATCH[3]}"
  case "$pre" in
    "") ;;
    beta.[0-9]*) slot="${pre#beta.}"; [ "$slot" -le 98 ] || slot=98 ;;
    nightly.*) slot=0 ;;
    *) echo "error: unknown pre-release '$pre'" >&2; return 1 ;;
  esac
  echo $(( (maj * 10000 + min * 100 + pat) * 100 + slot ))
}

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
    ver="${2:-$(sed -n 's/^version = "\(.*\)"/\1/p' "$ROOT/Cargo.toml" | head -1)}"; ver="${ver#v}"
    code="$(version_code "$ver")" || exit 1
    echo "==> Version $ver (versionCode $code)"
    pw="$(password)" || { echo "error: keychain item '$SERVICE' not found" >&2; exit 1; }
    (cd "$ROOT/GiroCrabAndroid" && GIROCRAB_ANDROID_KEYSTORE="$KEYSTORE" GIROCRAB_ANDROID_KEYSTORE_PASSWORD="$pw" \
      GIROCRAB_ANDROID_VERSION_NAME="$ver" GIROCRAB_ANDROID_VERSION_CODE="$code" \
      ./gradlew assembleDebug --console=plain -q)
    mkdir -p "$ROOT/dist"
    cp "$ROOT/GiroCrabAndroid/app/build/outputs/apk/debug/app-debug.apk" "$ROOT/dist/GiroCrab-Android-alpha.apk"
    certs="$(apksigner verify --print-certs "$ROOT/dist/GiroCrab-Android-alpha.apk")" || { echo "error: APK signature check failed" >&2; exit 1; }
    echo "$certs" | grep -i 'SHA-256 digest' || { echo "error: no certificate fingerprint in APK" >&2; exit 1; }
    echo "==> Compare with the fingerprint in the release notes (signing.sh info)."
    ;;
  version)
    code="$(version_code "${2:?usage: $0 version <tag>}")" || exit 1
    echo "${2#v} $code"
    ;;
  *) echo "usage: $0 init|info|build [version]|version <tag>" >&2; exit 2 ;;
esac
