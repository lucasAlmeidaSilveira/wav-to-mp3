#!/bin/bash
# Gera os arquivos de distribuição em dist/: DMG e ZIP com o app universal, e os SHA-256.
# A versão vem do CFBundleShortVersionString do Resources/Info.plist.
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="Áudio para MP3"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
BASE="Audio-para-MP3-$VERSION"

./scripts/build-app.sh --universal

rm -rf dist
mkdir -p dist

# DMG: o app e um atalho para Aplicativos, para arrastar e instalar.
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ditto "build/$APP_NAME.app" "$STAGE/$APP_NAME.app"
ln -s /Applications "$STAGE/Aplicativos"
hdiutil create -quiet -volname "$APP_NAME" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "dist/$BASE.dmg"

# ZIP (ditto preserva a assinatura e os atributos do bundle).
ditto -c -k --sequesterRsrc --keepParent "build/$APP_NAME.app" "dist/$BASE.zip"

(cd dist && shasum -a 256 "$BASE.dmg" "$BASE.zip" > SHA256SUMS.txt)
echo
cat dist/SHA256SUMS.txt
ls -lh dist
