#!/bin/zsh
# A page's own full screen, checked on a simulator without its window:
#
#   tools/fullscreen/run.sh SIMULATOR Search.app
#
# SIMULATOR is a test simulator's UDID (Search is installed afresh on it, with
# sync off), Search.app a Debug build for the simulator. Needs xcodegen.
set -e
if (( $# != 2 )) || [[ ! -d "$2" ]]; then
  print -u2 "Usage: $0 SIMULATOR Search.app"; exit 2
fi
APP=${2:A}
HERE=${0:A:h}
WORK=$(mktemp -d)
python3 -m http.server 8931 --bind 127.0.0.1 --directory "$HERE" >/dev/null 2>&1 &
SERVER=$!
trap 'kill $SERVER; rm -rf "$WORK"' EXIT
cp -R "$HERE/UI" "$HERE/project.yml" "$WORK/"
xcodegen -q --spec "$WORK/project.yml"
# The server can take a while to answer the first time.
until curl -s -o /dev/null http://127.0.0.1:8931/page.html; do kill -0 $SERVER || exit 1; sleep 0.5; done
xcrun simctl bootstatus "$1" -b >/dev/null
xcrun simctl uninstall "$1" com.officecommun.search 2>/dev/null || true
xcrun simctl install "$1" "$APP"
xcrun simctl spawn "$1" defaults write com.officecommun.search sync -bool false
xcrun simctl spawn "$1" defaults write com.officecommun.search welcomed -bool true
xcodebuild test -project "$WORK/FullScreen.xcodeproj" -scheme UI -destination "id=$1" \
  -derivedDataPath "$WORK/build" -parallel-testing-enabled NO 2>&1 | grep -E "error:|Test Case .*(passed|failed)|\*\* TEST"
exit ${pipestatus[1]}
