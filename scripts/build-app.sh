#!/bin/bash
# Compila em release e monta "build/Áudio para MP3.app" (assinatura ad-hoc, para uso local).
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="Áudio para MP3"
APP="build/$APP_NAME.app"

swift build -c release --product AudioParaMP3
BIN_DIR="$(swift build -c release --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/AudioParaMP3" "$APP/Contents/MacOS/AudioParaMP3"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
plutil -lint "$APP/Contents/Info.plist" >/dev/null

codesign --force --sign - "$APP"
echo "Pronto: $APP"
