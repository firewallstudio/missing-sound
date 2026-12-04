#!/bin/zsh
# Runs the in-app self-test against a fresh store in /tmp. Exit code 0 when every check passed.
set -u
rm -rf ~/Library/Saved\ Application\ State/com.firewallstudio.sesstudyosu.savedState
store=/tmp/SesStudyosu-self.store
rm -f $store $store-shm $store-wal
APP_STORE=$store ~/Applications/SesStudyosu.app/Contents/MacOS/SesStudyosu --selftest
