#!/bin/bash
set -e
cd "$(dirname "$0")"

app=build/Build/Products/Release/personal-whisper.app
identity="personal-whisper Signing"
bundle_id=com.personalwhisper.app

xcodegen generate
xcodebuild -project PersonalWhisper.xcodeproj -scheme PersonalWhisper -configuration Release -derivedDataPath build build CODE_SIGNING_ALLOWED=NO

if security find-identity -v -p codesigning | grep -q "$identity"; then
  codesign --force --deep --sign "$identity" --identifier "$bundle_id" "$app"
else
  codesign --force --deep --sign - --identifier "$bundle_id" "$app"
  echo "Ad-hoc build: permissions reset on every rebuild. Run \`tccutil reset Accessibility $bundle_id\` and \`tccutil reset Microphone $bundle_id\`, then grant again."
fi

# ASK OWNER before running with --install
if [ "$1" = "--install" ]; then
  pkill -x personal-whisper || true
  rm -rf ~/Applications/personal-whisper.app
  cp -R "$app" ~/Applications/
  open ~/Applications/personal-whisper.app
fi
