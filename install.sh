#!/bin/bash
# Installs the latest Ses Stüdyosu release from GitHub, no build needed (S-021):
#   curl -fsSL https://raw.githubusercontent.com/firewallstudio/ses-studyosu/master/install.sh | bash
set -euo pipefail
REPO="firewallstudio/ses-studyosu"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "▶ Son sürüm indiriliyor..."
curl -fL --progress-bar "https://github.com/$REPO/releases/latest/download/SesStudyosu.zip" -o "$TMP/SesStudyosu.zip"
ditto -x -k "$TMP/SesStudyosu.zip" "$TMP"

# Only a package signed with the firewallstudio release certificate is installed.
REQ='identifier "com.firewallstudio.sesstudyosu" and certificate leaf = H"C30DADBB306E2BACBDA0FC550D1091A02A92E7B9"'
if ! codesign --verify --deep --strict -R "=$REQ" "$TMP/SesStudyosu.app" 2>/dev/null; then
  echo "✖ İndirilen paket firewallstudio sertifikasıyla imzalı değil. Hiçbir şey kurulmadı." >&2
  exit 1
fi

DEST=/Applications
[[ -w "$DEST" ]] || DEST="$HOME/Applications"
mkdir -p "$DEST"
pkill -x SesStudyosu 2>/dev/null || true
sleep 0.5
rm -rf "$DEST/SesStudyosu.app"
ditto "$TMP/SesStudyosu.app" "$DEST/SesStudyosu.app"
xattr -dr com.apple.quarantine "$DEST/SesStudyosu.app" 2>/dev/null || true
open "$DEST/SesStudyosu.app"

echo "✅ Ses Stüdyosu kuruldu: $DEST/SesStudyosu.app. Sonraki sürümler uygulamanın içinden güncellenir."
