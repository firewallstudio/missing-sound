#!/bin/bash
# Builds, signs, checks and publishes a Missing Sound release on GitHub (S-021), Missing's layout.
#   ./release.sh            build the version in VERSION, sign, verify, publish
#   ./release.sh --dry-run  everything but publishing (the zips stay in ~/Library/Developer/SesStudyosu/dist)
#
# Needs:
#   - "Missing Code Signing" in the keychain (the firewallstudio release certificate)
#   - gh (GitHub CLI) with write access to $REPO
#   - VERSION, CHANGELOG.md and CHANGELOG.tr.md updated, committed and pushed
#
# The release carries two zips of the same signed app: MissingSound.zip ("Missing Sound.app") and
# SesStudyosu.zip (the bundle under its first name), which the updaters of 0.2.0 and older ask for.
# The notes are the CHANGELOG.md section, then the CHANGELOG.tr.md section under "## Türkçe":
# the apps show the Turkish part (ReleaseNotes.turkish, turkishNotes).
set -euo pipefail
cd "$(dirname "$0")"

REPO="firewallstudio/missing-sound"
IDENTITY="Missing Code Signing"
REQ='identifier "com.firewallstudio.sesstudyosu" and certificate leaf = H"C30DADBB306E2BACBDA0FC550D1091A02A92E7B9"'
DRY=0
[[ "${1:-}" == "--dry-run" ]] && DRY=1

VERSION="$(tr -d '[:space:]' < VERSION)"
TAG="v$VERSION"
# Outside the repo: the exFAT volume adds ._ files that break the signature.
DIST="$HOME/Library/Developer/SesStudyosu/dist"
fail() { echo "❌ $*" >&2; exit 1; }

[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "Invalid VERSION: $VERSION"
command -v gh >/dev/null || fail "gh is missing: brew install gh"
security find-identity -p codesigning | grep -q "\"$IDENTITY\"" || fail "\"$IDENTITY\" is not in the keychain."
grep -qF "$REQ" install.sh || fail "The signature rule in install.sh differs from release.sh."
grep -qF 'C30DADBB306E2BACBDA0FC550D1091A02A92E7B9' Sources/SesStudyosu/Engine/Updater.swift \
  || fail "The signature rule in Updater.swift differs from release.sh."

# The release is built from the commit the tag points to, which must be on GitHub.
[[ -z "$(git status --porcelain -- Sources engine build.sh Info.plist.in VERSION CHANGELOG.md CHANGELOG.tr.md Package.swift)" ]] \
  || fail "There are uncommitted changes. Commit and push first."
BRANCH="$(git rev-parse --abbrev-ref HEAD)"
git fetch -q origin "$BRANCH" --tags
[[ "$(git rev-parse HEAD)" == "$(git rev-parse "origin/$BRANCH")" ]] || fail "Local $BRANCH differs from origin/$BRANCH. Push first."
for log in CHANGELOG.md CHANGELOG.tr.md; do
  grep -q "^## $VERSION\$" "$log" || fail "$log has no \"## $VERSION\" heading."
done
if [[ $DRY == 0 ]] && gh release view "$TAG" -R "$REPO" >/dev/null 2>&1; then fail "$TAG is already published."; fi

if ! git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
  git tag "$TAG"
  echo "▶ created $TAG"
fi
[[ "$(git rev-parse "$TAG^{commit}")" == "$(git rev-parse HEAD)" ]] || fail "$TAG points to another commit."
if [[ $DRY == 0 ]]; then git push -q origin "$TAG"; fi

# Build and sign into dist/ (the installed copy is left alone)
rm -rf "$DIST"
mkdir -p "$DIST"
SIGN_IDENTITY="$IDENTITY" ./build.sh --out "$DIST"
APP="$DIST/Missing Sound.app"

codesign --verify --deep --strict -R "=$REQ" "$APP" || fail "The signature does not match the updater's rule."
[[ "$(defaults read "$APP/Contents/Info.plist" CFBundleShortVersionString)" == "$VERSION" ]] || fail "The version in the bundle is not $VERSION."
[[ -f "$APP/Contents/Resources/engine/ses_engine/__main__.py" && -f "$APP/Contents/Resources/engine/bootstrap.sh" ]] \
  || fail "The voice engine is missing from the bundle."
[[ ! -d "$APP/Contents/Resources/engine/tests" ]] || fail "The engine tests are in the bundle."
echo "✔ signature verified ($IDENTITY)"

# Clean zips: no ._ / __MACOSX, so unzipping keeps the signature intact
xattr -cr "$APP"
ZIP="$DIST/MissingSound.zip"
OLDZIP="$DIST/SesStudyosu.zip"
mkdir "$DIST/first-name"
ditto "$APP" "$DIST/first-name/SesStudyosu.app"
(cd "$DIST" && ditto -c -k --norsrc --noextattr --noqtn --keepParent "Missing Sound.app" MissingSound.zip)
(cd "$DIST/first-name" && ditto -c -k --norsrc --noextattr --noqtn --keepParent SesStudyosu.app ../SesStudyosu.zip)
rm -rf "$DIST/first-name"
CHECK="$(mktemp -d)"
trap 'rm -rf "$CHECK"' EXIT
check_zip() {  # <zip> <app name inside>
  if unzip -Z1 "$1" | grep -qE '(^|/)\._|__MACOSX|\.DS_Store'; then fail "$(basename "$1") contains ._ / __MACOSX / .DS_Store."; fi
  mkdir "$CHECK/$2.d"
  unzip -q "$1" -d "$CHECK/$2.d"
  codesign --verify --deep --strict -R "=$REQ" "$CHECK/$2.d/$2" || fail "The app unpacked from $(basename "$1") has an invalid signature."
  echo "✔ $(basename "$1") ready ($(du -h "$1" | cut -f1 | tr -d ' '))"
}
check_zip "$ZIP" "Missing Sound.app"
check_zip "$OLDZIP" "SesStudyosu.app"

section() { awk -v v="## $VERSION" '$0==v {on=1; next} on && /^## / {exit} on {print}' "$1" | sed '/^[[:space:]]*$/d'; }
NOTES="$(mktemp)"
{ section CHANGELOG.md; echo; echo "## Türkçe"; echo; section CHANGELOG.tr.md; } > "$NOTES"

if [[ $DRY == 1 ]]; then
  echo "ℹ︎ --dry-run: nothing published. $DIST holds Missing Sound.app and both zips. The notes:"
  cat "$NOTES"
  rm -f "$NOTES"
  exit 0
fi

gh release create "$TAG" "$ZIP" "$OLDZIP" -R "$REPO" --verify-tag --title "Missing Sound $VERSION" --notes-file "$NOTES"
rm -f "$NOTES"
rm -rf "$DIST"
echo "✅ Missing Sound $VERSION is published: https://github.com/$REPO/releases/tag/$TAG"
