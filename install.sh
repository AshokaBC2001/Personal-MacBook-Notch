#!/bin/zsh
# Builds Personal Notch, installs it to /Applications, and (re)starts it.
set -euo pipefail
cd "$(dirname "$0")"

./build.sh

pkill -f "Personal Notch.app/Contents/MacOS/PersonalNotch" 2>/dev/null || true
sleep 0.5

rm -rf "/Applications/Personal Notch.app"
cp -R "build/Personal Notch.app" "/Applications/Personal Notch.app"

# Keep only the installed copy: drop the build output so macOS doesn't
# list a second "Personal Notch" in Spotlight / Open With.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
    -u "build/Personal Notch.app" 2>/dev/null || true
rm -rf "build/Personal Notch.app"

open "/Applications/Personal Notch.app"
echo "Installed: /Applications/Personal Notch.app"
