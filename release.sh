#!/bin/bash
# Builds, signs, checks and publishes a Ses Stüdyosu release on GitHub (S-021), Missing's layout.
#   ./release.sh            build the version in VERSION, sign, verify, publish
#   ./release.sh --dry-run  everything but publishing (SesStudyosu.zip stays in ~/Library/Developer/SesStudyosu/dist)
#
# Needs:
#   - "Missing Code Signing" in the keychain (the firewallstudio release certificate)
#   - gh (GitHub CLI) with write access to $REPO
#   - VERSION and CHANGELOG.md updated, committed and pushed
set -euo pipefail
cd "$(dirname "$0")"

REPO="firewallstudio/ses-studyosu"
IDENTITY="Missing Code Signing"
REQ='identifier "com.firewallstudio.sesstudyosu" and certificate leaf = H"C30DADBB306E2BACBDA0FC550D1091A02A92E7B9"'
DRY=0
[[ "${1:-}" == "--dry-run" ]] && DRY=1

VERSION="$(tr -d '[:space:]' < VERSION)"
TAG="v$VERSION"
# Outside the repo: the exFAT volume adds ._ files that break the signature.
DIST="$HOME/Library/Developer/SesStudyosu/dist"
fail() { echo "❌ $*" >&2; exit 1; }

[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "Geçersiz VERSION: $VERSION"
command -v gh >/dev/null || fail "gh yok: brew install gh"
security find-identity -p codesigning | grep -q "\"$IDENTITY\"" || fail "Anahtar Zinciri'nde \"$IDENTITY\" yok."
grep -qF "$REQ" install.sh || fail "install.sh'teki imza kuralı release.sh ile aynı değil."
grep -qF 'C30DADBB306E2BACBDA0FC550D1091A02A92E7B9' Sources/SesStudyosu/Engine/Updater.swift \
  || fail "Updater.swift'teki imza kuralı release.sh ile aynı değil."

# The release is built from the commit the tag points to, which must be on GitHub.
[[ -z "$(git status --porcelain -- Sources engine build.sh Info.plist.in VERSION CHANGELOG.md Package.swift)" ]] \
  || fail "Commit'lenmemiş değişiklik var. Önce commit'le ve push et."
BRANCH="$(git rev-parse --abbrev-ref HEAD)"
git fetch -q origin "$BRANCH" --tags
[[ "$(git rev-parse HEAD)" == "$(git rev-parse "origin/$BRANCH")" ]] || fail "Yerel $BRANCH ile origin/$BRANCH farklı. Önce push et."
grep -q "^## $VERSION\$" CHANGELOG.md || fail "CHANGELOG.md'de \"## $VERSION\" başlığı yok."
if [[ $DRY == 0 ]] && gh release view "$TAG" -R "$REPO" >/dev/null 2>&1; then fail "$TAG zaten yayında."; fi

if ! git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
  git tag "$TAG"
  echo "▶ $TAG oluşturuldu"
fi
[[ "$(git rev-parse "$TAG^{commit}")" == "$(git rev-parse HEAD)" ]] || fail "$TAG başka bir commit'i gösteriyor."
if [[ $DRY == 0 ]]; then git push -q origin "$TAG"; fi

# Build and sign into dist/ (the installed copy is left alone)
rm -rf "$DIST"
mkdir -p "$DIST"
SIGN_IDENTITY="$IDENTITY" ./build.sh --out "$DIST"
APP="$DIST/SesStudyosu.app"

codesign --verify --deep --strict -R "=$REQ" "$APP" || fail "İmza, güncelleyicinin kuralına uymuyor."
[[ "$(defaults read "$APP/Contents/Info.plist" CFBundleShortVersionString)" == "$VERSION" ]] || fail "Paketteki sürüm $VERSION değil."
[[ -f "$APP/Contents/Resources/engine/ses_engine/__main__.py" && -f "$APP/Contents/Resources/engine/bootstrap.sh" ]] \
  || fail "Pakette ses motoru yok."
[[ ! -d "$APP/Contents/Resources/engine/tests" ]] || fail "Pakette motor testleri var."
echo "✔ İmza doğrulandı ($IDENTITY)"

# Clean zip: no ._ / __MACOSX, so unzipping keeps the signature intact
ZIP="$DIST/SesStudyosu.zip"
xattr -cr "$APP"
(cd "$DIST" && ditto -c -k --norsrc --noextattr --noqtn --keepParent SesStudyosu.app SesStudyosu.zip)
if unzip -Z1 "$ZIP" | grep -qE '(^|/)\._|__MACOSX|\.DS_Store'; then fail "Zip'te ._ / __MACOSX / .DS_Store var."; fi
CHECK="$(mktemp -d)"
trap 'rm -rf "$CHECK"' EXIT
unzip -q "$ZIP" -d "$CHECK"
codesign --verify --deep --strict -R "=$REQ" "$CHECK/SesStudyosu.app" || fail "Zip'ten açılan uygulamanın imzası geçersiz."
echo "✔ SesStudyosu.zip hazır ($(du -h "$ZIP" | cut -f1 | tr -d ' '))"

if [[ $DRY == 1 ]]; then
  echo "ℹ︎ --dry-run: yayınlanmadı. $DIST içinde SesStudyosu.app ve SesStudyosu.zip duruyor."
  exit 0
fi

NOTES="$(mktemp)"
awk -v v="## $VERSION" '$0==v {on=1; next} on && /^## / {exit} on {print}' CHANGELOG.md | sed '/^[[:space:]]*$/d' > "$NOTES"
gh release create "$TAG" "$ZIP" -R "$REPO" --verify-tag --title "Ses Stüdyosu $VERSION" --notes-file "$NOTES"
rm -f "$NOTES"
rm -rf "$DIST"
echo "✅ Ses Stüdyosu $VERSION yayında: https://github.com/$REPO/releases/tag/$TAG"
