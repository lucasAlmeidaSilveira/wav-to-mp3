#!/bin/bash
# Compila em release e monta "build/Áudio para MP3.app" (assinatura ad-hoc).
#   ./scripts/build-app.sh              só a arquitetura desta máquina (mais rápido)
#   ./scripts/build-app.sh --universal  Apple Silicon + Intel, para distribuir
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="Áudio para MP3"
APP="build/$APP_NAME.app"
UNIVERSAL=0
[[ "${1:-}" == "--universal" ]] && UNIVERSAL=1

if [[ $UNIVERSAL == 1 ]]; then
  BINS=()
  for arch in arm64 x86_64; do
    swift build -c release --product AudioParaMP3 --triple "$arch-apple-macosx14.0"
    BINS+=("$(swift build -c release --triple "$arch-apple-macosx14.0" --show-bin-path)/AudioParaMP3")
  done
  mkdir -p build
  lipo -create "${BINS[@]}" -output build/AudioParaMP3
  BIN=build/AudioParaMP3
else
  swift build -c release --product AudioParaMP3
  BIN="$(swift build -c release --show-bin-path)/AudioParaMP3"
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/AudioParaMP3"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# O LAME vai compilado dentro do app: a licença dele (LGPL) acompanha.
cp Sources/CLame/COPYING "$APP/Contents/Resources/LAME-COPYING.txt"
cp Sources/CLame/LICENSE "$APP/Contents/Resources/LAME-LICENSE.txt"
plutil -lint "$APP/Contents/Info.plist" >/dev/null

codesign --force --sign - "$APP"
echo "Pronto: $APP ($(lipo -archs "$APP/Contents/MacOS/AudioParaMP3"))"
