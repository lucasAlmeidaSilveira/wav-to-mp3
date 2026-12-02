#!/bin/bash
# Compila e instala em /Applications (ou na pasta passada como argumento).
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="Áudio para MP3"
DEST="${1:-/Applications}"

./scripts/build-app.sh

# Fecha a versão aberta, se houver, antes de substituir.
if pgrep -x AudioParaMP3 >/dev/null; then
  osascript -e 'tell application id "io.github.lucasalmeidasilveira.AudioParaMP3" to quit' >/dev/null 2>&1 || true
  sleep 1
fi

rm -rf "$DEST/$APP_NAME.app"
ditto "build/$APP_NAME.app" "$DEST/$APP_NAME.app"
# Registra no Launch Services (ícone, "Abrir com") sem precisar abrir o app.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST/$APP_NAME.app"
echo "Instalado em $DEST/$APP_NAME.app"
