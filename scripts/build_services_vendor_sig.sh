#!/usr/bin/env bash
# Build patches/services-vendor-sig.dex (Windows / Git Bash, local SDK) from
# patches/vendor-sig/RmxVendorPlatformSig.java.  scripts/patch_services_vendor_sig.py
# adds it to system/framework/services.jar (docs D61/D62).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BT="${BUILD_TOOLS:-/d/AndroidSDK/build-tools/36.0.0}"
ANDROID_JAR="${ANDROID_JAR:-/d/AndroidSDK/platforms/android-37.0/android.jar}"
JAVA_HOME="${JAVA_HOME:-/d/Program Files/Android/Android Studio/jbr}"
win() { if command -v cygpath >/dev/null 2>&1; then cygpath -w "$1"; else printf '%s' "$1"; fi; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/classes" "$TMP/dex"
"$JAVA_HOME/bin/javac.exe" --release 17 -classpath "$(win "$ANDROID_JAR")" \
  -d "$(win "$TMP/classes")" "$(win "$ROOT/patches/vendor-sig/RmxVendorPlatformSig.java")"
CLASSES=()
while IFS= read -r f; do CLASSES+=("$(win "$f")"); done < <(find "$TMP/classes" -name '*.class' | sort)
JAVA_HOME="$JAVA_HOME" "$BT/d8.bat" --release --min-api 35 --lib "$(win "$ANDROID_JAR")" \
  --output "$(win "$TMP/dex")" "${CLASSES[@]}"
cp "$TMP/dex/classes.dex" "$ROOT/patches/services-vendor-sig.dex"
echo "dex: $ROOT/patches/services-vendor-sig.dex"
