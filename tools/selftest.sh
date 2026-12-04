#!/bin/zsh
# Runs the in-app self-test with the real engine on a fresh data folder in /tmp.
# Reuses an installed runtime and models; set APP_RUNTIME / APP_MODELS to choose them.
# Exit code 0 when every check passed.
set -u
rm -rf ~/Library/Saved\ Application\ State/com.firewallstudio.sesstudyosu.savedState
data=/tmp/SesStudyosu-self
rm -rf $data; mkdir -p $data
support="$HOME/Library/Application Support/SesStudyosu"
: ${APP_RUNTIME:=$([[ -x "$support/runtime/venv/bin/python" ]] && echo "$support/runtime" || echo /tmp/ses-runtime)}
: ${APP_MODELS:=$([[ -d "$support/modeller/hub" ]] && echo "$support/modeller" || echo "$HOME/.cache/huggingface")}
echo "runtime: $APP_RUNTIME"; echo "models:  $APP_MODELS"
APP_DATA=$data APP_RUNTIME=$APP_RUNTIME APP_MODELS=$APP_MODELS "$(${0:A:h}/app-path.sh)/Contents/MacOS/SesStudyosu" --selftest
