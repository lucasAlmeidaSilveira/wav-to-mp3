#!/bin/bash
# Roda os testes. Com só as Command Line Tools (sem Xcode), o SwiftPM não acha o
# framework Testing sozinho: passamos o caminho dele explicitamente.
set -euo pipefail
cd "$(dirname "$0")/.."

DEV="$(xcode-select -p)"
FW="$DEV/Library/Developer/Frameworks"
LIB="$DEV/Library/Developer/usr/lib"
if [[ -d "$FW/Testing.framework" ]]; then
  exec swift test \
    -Xswiftc -F -Xswiftc "$FW" \
    -Xlinker -F -Xlinker "$FW" -Xlinker -rpath -Xlinker "$FW" -Xlinker -rpath -Xlinker "$LIB" "$@"
fi
exec swift test "$@"
