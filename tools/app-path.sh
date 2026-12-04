#!/bin/zsh
# Where build.sh installs the app: ~/Applications when it is writable,
# otherwise ~/Library/Developer/SesStudyosu/Applications (on some Macs ~/Applications belongs to root).
if [[ -w "$HOME/Applications" || ! -e "$HOME/Applications" && -w "$HOME" ]]; then
  echo "$HOME/Applications/SesStudyosu.app"
else
  echo "$HOME/Library/Developer/SesStudyosu/Applications/SesStudyosu.app"
fi
