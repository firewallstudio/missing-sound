#!/bin/zsh
# Builds Missing Sound and installs it to ~/Applications/Missing Sound.app.
# The Swift target, the executable and the build folders keep the first name, SesStudyosu.
# Build products live in ~/Library/Developer/SesStudyosu, outside the repo
# (and outside Dropbox or iCloud, which would try to sync them).
#
# Usage: ./build.sh              release build, install
#        ./build.sh --debug      debug build, install
#        ./build.sh --open       install, then quit the running copy and open the new one
#        ./build.sh --out <dir>  build "<dir>/Missing Sound.app" instead of installing (release.sh)
set -euo pipefail
here=${0:A:h}
name="SesStudyosu"
appname="Missing Sound"
scratch="$HOME/Library/Developer/$name/build"
config=release
[[ " $* " == *" --debug "* ]] && config=debug
out=""
args=("$@")
for ((i = 1; i <= ${#args}; i++)); do [[ "${args[i]}" == --out ]] && out="${args[i+1]}"; done
version="$(tr -d '[:space:]' < "$here/VERSION")"

# Sign with the firewallstudio release certificate ("Missing Code Signing", the same one Missing
# uses) when it is in the keychain: the updater only installs packages signed with it, and the
# microphone permission stays when an update replaces a local build. Otherwise the Apple
# Development certificate, otherwise ad hoc.
identity="${SIGN_IDENTITY:-}"
if [[ -z "$identity" ]] && security find-identity -p codesigning 2>/dev/null | grep -q '"Missing Code Signing"'; then
  identity="Missing Code Signing"
fi
if [[ -z "$identity" ]]; then
  identity=$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 -o '"Apple Development: [^"]*"' | tr -d '"' || true)
fi
[[ -n "$identity" ]] || identity=-

# Command Line Tools without Xcode: the newest SDK makes SwiftUI's @State a macro, but CLT ships
# no SwiftUI macro plugin, and SwiftPM's swiftbuild backend fails to start. Use the native build
# system and the newest SDK that still works (same workaround as Missing's build.sh).
dev="$(xcode-select -p 2>/dev/null || true)"
if [[ -z "${SDKROOT:-}" && "$dev" == */CommandLineTools ]] && [[ -z "$(print -l "$dev"/usr/lib/swift/host/plugins/libSwiftUIMacros*(N))" ]]; then
  for s in MacOSX26.5 MacOSX26; do
    if [[ -d "$dev/SDKs/$s.sdk" ]]; then export SDKROOT="$dev/SDKs/$s.sdk"; break; fi
  done
fi
export SWIFTPM_BUILD_SYSTEM=native

build_log=$(mktemp)
build_ok=1
swift build --build-system native -c "$config" --package-path "$here" --scratch-path "$scratch" > "$build_log" 2>&1 || build_ok=0
grep -E "error|warning|Build complete" "$build_log" | grep -v "^\[" || true
rm -f "$build_log"
[[ "$build_ok" == 1 ]] || { echo "build failed"; exit 1; }
bin="$scratch/$config/$name"
[[ -x "$bin" ]] || { echo "build failed"; exit 1; }
# swift build can report success while an edited file failed to compile. Catch that.
stale=$(find "$here/Sources" -name '*.swift' ! -name '._*' -newer "$bin" | head -1)
if [[ -n "$stale" ]]; then
  echo "build failed: binary is older than $stale"
  swift build --build-system native -c $config --package-path "$here" --scratch-path "$scratch" 2>&1 | grep -E "error" | head -20
  exit 1
fi

if [[ -n "$out" ]]; then app="${out:A}/$appname.app"; else app="$("$here/tools/app-path.sh")"; fi
mkdir -p "${app:h}"
rm -rf "$app"
# A build installed under the first name is this app too: one copy only.
[[ -n "$out" ]] || rm -rf "${app:h}/$name.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/$name"
sed -e "s/__BUILD__/$(date +%Y%m%d%H%M)/" -e "s/__VERSION__/$version/" "$here/Info.plist.in" > "$app/Contents/Info.plist"
# The icon: Icon/AppIcon.icon -> Resources/Assets.car + AppIcon.icns, rebuilt when it changed.
if [[ -d "$here/Icon/AppIcon.icon" ]] && xcrun --find actool >/dev/null 2>&1; then
  car="$here/Resources/Assets.car"
  if [[ ! -f "$car" || -n "$(find "$here/Icon/AppIcon.icon" -newer "$car" | head -1)" ]]; then
    "$here/tools/make_icon.sh"
  fi
  cp -X "$car" "$here/Resources/AppIcon.icns" "$app/Contents/Resources/"
elif [[ -f "$here/Resources/AppIcon.icns" ]]; then
  # No Xcode: the classic icon from tools/classic_icon.swift (S-023)
  cp -X "$here/Resources/AppIcon.icns" "$app/Contents/Resources/"
fi
# The voice engine: engine/ without tests and caches (docs/HANDOFF.md)
rsync -a --delete --exclude tests --exclude __pycache__ --exclude '._*' --exclude .pytest_cache "$here/engine/" "$app/Contents/Resources/engine/"
xattr -cr "$app"
codesign --force --sign "$identity" "$app" 2>&1 | grep -v "replacing existing signature" || true
echo "installed $app $version (signed: ${identity})"

if [[ " $* " == *" --open "* ]]; then
  osascript -e 'quit app id "com.firewallstudio.sesstudyosu"' 2>/dev/null || true
  sleep 0.5
  open "$app"
fi
