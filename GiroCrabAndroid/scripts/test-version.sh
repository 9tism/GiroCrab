#!/usr/bin/env bash
# Checks signing.sh's tag -> versionName/versionCode mapping (no Android SDK needed).
set -euo pipefail
S="$(dirname "${BASH_SOURCE[0]}")/signing.sh"
check() { [ "$("$S" version "$1")" = "$2" ] || { echo "FAIL $1: got '$("$S" version "$1")', want '$2'" >&2; exit 1; }; }
check v0.9.4 "0.9.4 90499"
check 0.9.4-beta.2 "0.9.4-beta.2 90402"
check v0.9.4-nightly.20261214 "0.9.4-nightly.20261214 90400"
check v1.0.0 "1.0.0 1000099"
# monotonic: nightly < beta < stable < next patch
a=$("$S" version 0.9.4-nightly.20261214 | cut -d' ' -f2); b=$("$S" version 0.9.4-beta.1 | cut -d' ' -f2)
c=$("$S" version 0.9.4 | cut -d' ' -f2); d=$("$S" version 0.9.5-nightly.20270101 | cut -d' ' -f2)
[ "$a" -lt "$b" ] && [ "$b" -lt "$c" ] && [ "$c" -lt "$d" ] || { echo "FAIL ordering" >&2; exit 1; }
if "$S" version bogus 2>/dev/null; then echo "FAIL: bogus accepted" >&2; exit 1; fi
echo ok
