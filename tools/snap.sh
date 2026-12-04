#!/bin/zsh
# Snapshots of every screen in docs/STORIES.md, with sample state and no engine.
# Usage: tools/snap.sh                                   all scenes and Settings
#        APP_SNAPSHOT_PAGES=generate-idle,player tools/snap.sh
set -u
app="$(${0:A:h}/app-path.sh)/Contents/MacOS/SesStudyosu"
data=/tmp/SesStudyosu-snap
shots=/tmp/SesStudyosu-shots
rm -rf ~/Library/Saved\ Application\ State/com.firewallstudio.sesstudyosu.savedState
rm -rf $data $shots
mkdir -p $data
APP_DATA=$data APP_SNAPSHOT=$shots $app "$@"
