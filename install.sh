#!/bin/bash
# Installs the latest Missing Sound release from GitHub, no build needed (S-021):
#   curl -fsSL https://raw.githubusercontent.com/firewallstudio/missing-sound/master/install.sh | bash
set -euo pipefail
REPO="firewallstudio/missing-sound"
APP="Missing Sound.app"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "▶ Downloading the latest release..."
curl -fL --progress-bar "https://github.com/$REPO/releases/latest/download/MissingSound.zip" -o "$TMP/MissingSound.zip"
ditto -x -k "$TMP/MissingSound.zip" "$TMP"

# Only a package signed with the firewallstudio release certificate is installed.
REQ='identifier "com.firewallstudio.sesstudyosu" and certificate leaf = H"C30DADBB306E2BACBDA0FC550D1091A02A92E7B9"'
if ! codesign --verify --deep --strict -R "=$REQ" "$TMP/$APP" 2>/dev/null; then
  echo "✖ The download is not signed with the firewallstudio certificate. Nothing was installed." >&2
  exit 1
fi

DEST=/Applications
[[ -w "$DEST" ]] || DEST="$HOME/Applications"
mkdir -p "$DEST"
pkill -x SesStudyosu 2>/dev/null || true
sleep 0.5
# SesStudyosu.app is this app under its first name (0.2.0 and older): the new copy replaces it.
rm -rf "$DEST/$APP" "$DEST/SesStudyosu.app"
ditto "$TMP/$APP" "$DEST/$APP"
xattr -dr com.apple.quarantine "$DEST/$APP" 2>/dev/null || true
open "$DEST/$APP"

echo "✅ Missing Sound is installed: $DEST/$APP. Later versions update from inside the app."
