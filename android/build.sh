#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
VERSION_OVERRIDE="${1:-}"

cd "$SCRIPT_DIR"

# Generate a clean self-signed release keystore if caller did not supply one via env
if [[ -z "${ANDROID_KEYSTORE_PATH:-}" || ! -f "${ANDROID_KEYSTORE_PATH:-}" ]]; then
    AUTO_KS="$SCRIPT_DIR/build/wpmpill-release.p12"
    mkdir -p "$SCRIPT_DIR/build"
    if [[ ! -f "$AUTO_KS" ]]; then
        keytool -genkeypair -noprompt \
            -keystore "$AUTO_KS" \
            -storetype PKCS12 \
            -alias wpmpill \
            -keyalg RSA \
            -keysize 2048 \
            -validity 10000 \
            -storepass wpmpill \
            -keypass wpmpill \
            -dname "CN=WPMPill, O=TashinsMotion, C=US" >/dev/null 2>&1
    fi
    export ANDROID_KEYSTORE_PATH="$AUTO_KS"
    export ANDROID_KEYSTORE_PASSWORD="wpmpill"
    export ANDROID_KEY_ALIAS="wpmpill"
    export ANDROID_KEY_PASSWORD="wpmpill"
fi

GRADLE_ARGS=(assembleRelease --no-daemon)
if [[ -n "$VERSION_OVERRIDE" ]]; then
    GRADLE_ARGS+=("-PwpmVersionName=${VERSION_OVERRIDE}")
fi

echo "Building signed release APK for WPMPill Android..."
gradle "${GRADLE_ARGS[@]}"

APK_OUT="$SCRIPT_DIR/app/build/outputs/apk/release/app-release.apk"
if [[ ! -f "$APK_OUT" ]]; then
    echo "ERROR: Expected APK not found at $APK_OUT" >&2
    exit 1
fi

echo "Built successfully: $APK_OUT ($(wc -c < "$APK_OUT") bytes)"
