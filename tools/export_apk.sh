#!/usr/bin/env bash
# Exporte et signe build/escale-idle.apk (utilisé par la CI).
# ANDROID_SIGNING_KEY = "motdepasse:keystore PKCS12 en base64", alias escaleidle.
# Absent : clé temporaire, l'APK ne pourra pas mettre à jour une version installée.
set -euo pipefail

: "${VERSION_CODE:?numéro de version manquant}"
WORK=$(mktemp -d)
KEYSTORE="$WORK/signature.p12"
umask 077

if [ -n "${ANDROID_SIGNING_KEY:-}" ]; then
  # Un copier-coller depuis un téléphone peut ajouter des espaces ou des retours à la ligne.
  KEY=$(printf %s "$ANDROID_SIGNING_KEY" | tr -d '[:space:]')
  PASS=${KEY%%:*}
  if [ -n "${GITHUB_ACTIONS:-}" ]; then echo "::add-mask::$PASS"; fi
  if ! printf %s "${KEY#*:}" | base64 -d > "$KEYSTORE" 2>/dev/null \
    || ! KS_PASS="$PASS" keytool -list -keystore "$KEYSTORE" -storepass:env KS_PASS -alias escaleidle > /dev/null 2>&1; then
    echo "::error::Le secret ANDROID_SIGNING_KEY est illisible : il a sans doute été collé en partie."
    exit 1
  fi
  ARTIFACT=escale-idle-apk
else
  echo "::warning::Secret ANDROID_SIGNING_KEY absent : clé temporaire, cet APK ne peut pas mettre à jour une version installée."
  PASS=temporaire
  keytool -genkeypair -keystore "$KEYSTORE" -storetype PKCS12 -storepass "$PASS" -alias escaleidle \
    -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Escale Idle" 2> /dev/null
  ARTIFACT=escale-idle-apk-cle-temporaire
fi

sed -i -e "s|^version/code=.*|version/code=$VERSION_CODE|" \
  -e "s|^version/name=.*|version/name=\"0.1.$VERSION_CODE\"|" export_presets.cfg

mkdir -p build
GODOT_ANDROID_KEYSTORE_DEBUG_PATH="$KEYSTORE" \
GODOT_ANDROID_KEYSTORE_DEBUG_USER=escaleidle \
GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD="$PASS" \
  godot --headless --export-debug "Android" build/escale-idle.apk

APKSIGNER=$(ls "$ANDROID_SDK_ROOT"/build-tools/*/apksigner | sort -V | tail -1)
"$APKSIGNER" verify --print-certs build/escale-idle.apk | grep "certificate SHA-256"
if [ -n "${GITHUB_OUTPUT:-}" ]; then echo "artifact=$ARTIFACT" >> "$GITHUB_OUTPUT"; fi
