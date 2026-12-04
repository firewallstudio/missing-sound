#!/bin/zsh
# Kit unit tests. With Command Line Tools only, swift-testing lives outside the default search path.
set -eu
here=${0:A:h:h}
dev="$(xcode-select -p 2>/dev/null || true)"
if [[ -z "${SDKROOT:-}" && "$dev" == */CommandLineTools ]] && [[ -z "$(print -l "$dev"/usr/lib/swift/host/plugins/libSwiftUIMacros*(N))" ]]; then
  for s in MacOSX26.5 MacOSX26; do [[ -d "$dev/SDKs/$s.sdk" ]] && { export SDKROOT="$dev/SDKs/$s.sdk"; break; }; done
fi
args=(--build-system native --package-path "$here" --scratch-path ~/Library/Developer/SesStudyosu/test-build)
F=/Library/Developer/CommandLineTools/Library/Developer/Frameworks
[[ -d $F/Testing.framework ]] && args+=(-Xswiftc -F$F -Xlinker -F$F -Xlinker -rpath -Xlinker $F)
swift test "${args[@]}" "$@"
