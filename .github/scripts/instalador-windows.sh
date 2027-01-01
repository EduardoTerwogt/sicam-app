#!/usr/bin/env bash
# Compila la app de Windows y su instalador en build/sicam-windows.exe.
#   instalador-windows.sh <número>
set -euo pipefail
flutter build windows --release --build-name="0.1.$1" --build-number="$1" \
  --dart-define=API_URL="${API_URL:-}" --dart-define=PUBLISHABLE_KEY="${PUBLISHABLE_KEY:-}"
# Sin estas de Microsoft, la app no abre en una Windows recién instalada.
crt=$(ls -d "/c/Program Files/Microsoft Visual Studio/"*/*/VC/Redist/MSVC/*/x64/Microsoft.VC*.CRT | tail -n 1)
cp "$crt"/{msvcp140,vcruntime140,vcruntime140_1}.dll build/windows/x64/runner/Release/
MSYS2_ARG_CONV_EXCL='*' "/c/Program Files (x86)/Inno Setup 6/ISCC.exe" /Q "/DNumero=$1" 'windows\instalador.iss'
