#!/bin/bash
# Runs the Windows app (windows/, Electron) on this Mac for development.
# The repo is on an exFAT disk, which has no symlinks, so node_modules lives in a copy outside it.
#   tools/win-dev.sh                 run against a /tmp data folder, the installed runtime and models
#   tools/win-dev.sh shots           save a PNG of every page to /tmp/SesStudyosu-win-shots (no engine)
#   tools/win-dev.sh test            unit tests
#   tools/win-dev.sh selftest        generate, fix a part, merge and delete with the real engine (/tmp data)
# shots, test and selftest run in English; APP_LANG=tr runs them in Turkish (APP_LANG=tr tools/win-dev.sh shots).
# A plain run uses the language chosen in Settings > General, unless APP_LANG pins one.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEV="$HOME/Library/Developer/SesStudyosu/windows-dev"
mkdir -p "$DEV"
rsync -a --delete --exclude node_modules --exclude dist --exclude '._*' "$ROOT/windows/" "$DEV/"
cd "$DEV"
if [ ! -d node_modules/electron ] || [ package.json -nt node_modules/.stamp ]; then
  npm install --no-audit --no-fund
  touch node_modules/.stamp
  cp package-lock.json "$ROOT/windows/package-lock.json"
fi
SUPPORT="$HOME/Library/Application Support/SesStudyosu"
export APP_ENGINE="$ROOT/engine"
# The language stored by a development run must not change what the checks see
case "${1:-run}" in shots|test|selftest) export APP_LANG="${APP_LANG:-en}" ;; esac
case "${1:-run}" in
  shots) rm -rf /tmp/SesStudyosu-win-shots; APP_SHOTS=/tmp/SesStudyosu-win-shots npx electron . ; ls /tmp/SesStudyosu-win-shots ;;
  test)  npm test ;;
  selftest) rm -rf /tmp/SesStudyosu-win-selftest
         APP_SELFTEST=1 APP_DATA=/tmp/SesStudyosu-win-selftest APP_RUNTIME="${APP_RUNTIME:-$SUPPORT/runtime}" APP_MODELS="${APP_MODELS:-$SUPPORT/modeller}" npx electron . ;;
  *)     APP_DATA="${APP_DATA:-/tmp/SesStudyosu-win-data}" APP_RUNTIME="${APP_RUNTIME:-$SUPPORT/runtime}" APP_MODELS="${APP_MODELS:-$SUPPORT/modeller}" npx electron . ;;
esac
