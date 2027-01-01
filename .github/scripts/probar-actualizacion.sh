#!/usr/bin/env bash
# Comprueba en una Mac que la versión anterior pasa sola a la nueva.
#   probar-actualizacion.sh <app nueva> <carpeta de programas de Sparkle>
# La "anterior" es la misma app con número 1, una clave de un solo uso y un servidor local.
set -euo pipefail
nueva=$1 sparkle=$2
app=/Applications/sicam.app
datos=~/Library/Containers/mx.sicam.app/Data
t=$(mktemp -d)
trap 'kill %1 2>/dev/null || true' EXIT

version() { /usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$1/Contents/Info.plist"; }
clave() { # <archivo>: guarda la privada e imprime la pública
  swift - "$1" <<'S'
import CryptoKit
import Foundation
let k = Curve25519.Signing.PrivateKey()
try k.rawRepresentation.base64EncodedString()
  .write(toFile: CommandLine.arguments[1], atomically: true, encoding: .utf8)
print(k.publicKey.rawRepresentation.base64EncodedString())
S
}
publicar() { # <clave privada>
  "$(dirname "$0")/appcast.sh" "$(version "$nueva")" http://localhost:8123/app.zip \
    "$("$sparkle/sign_update" --ed-key-file "$1" "$t/web/app.zip")" > "$t/web/appcast.xml"
}
instalar_anterior() {
  rm -rf "$app" && ditto "$nueva" "$app"
  codesign -d --entitlements "$t/permisos.plist" --xml "$app"
  local p="$app/Contents/Info.plist"
  for c in 'Set :CFBundleVersion 1' "Set :SUPublicEDKey $publica" \
    'Set :SUFeedURL http://localhost:8123/appcast.xml' \
    'Add :NSAppTransportSecurity:NSAllowsLocalNetworking bool true'; do
    /usr/libexec/PlistBuddy -c "$c" "$p"
  done
  codesign -f -s - --entitlements "$t/permisos.plist" "$app"
  open "$app"
}
pulsar() { # <botón del aviso>
  osascript -e "tell application \"System Events\" to tell process \"sicam\" to click button \"$1\" of sheet 1 of window 1" 2>"$t/aviso"
}
esperar() { # <segundos> <orden...>
  local fin=$((SECONDS + $1)); shift
  until "$@"; do ((SECONDS < fin)) || return 1; sleep 2; done
}
cerrada() { ! pgrep -x sicam >/dev/null; }
es_nueva() { [[ $(version "$app" 2>/dev/null) == "$(version "$nueva")" ]]; }
falla() {
  echo "::error::$1"; cat "$t/aviso" "$t/web.log" || true
  log show --last 5m --style compact --predicate 'process == "sicam" OR process == "Autoupdate" OR eventMessage CONTAINS "Sparkle"' | tail -n 150
  exit 1
}

mkdir "$t/web"
ditto -c -k --keepParent "$nueva" "$t/web/app.zip"
python3 -m http.server 8123 --bind localhost --directory "$t/web" > "$t/web.log" 2>&1 &
publica=$(clave "$t/buena")
clave "$t/ajena" >/dev/null

echo 'Con una firma ajena, no se instala'
publicar "$t/ajena"
instalar_anterior
esperar 90 grep -q 'GET /app.zip' "$t/web.log" || falla 'No descargó la versión nueva'
! esperar 30 pulsar 'Actualizar ahora' || falla 'Ofreció una versión con firma ajena'
pkill -x sicam; esperar 20 cerrada; sleep 5
[[ $(version "$app") == 1 ]] || falla 'Instaló una versión con firma ajena'

probar() { # <botón>
  publicar "$t/buena"
  instalar_anterior
  echo guardado > "$datos/Documents/prueba.txt"
  esperar 120 pulsar "$1" || falla "No avisó de la versión nueva"
  if [[ $1 == 'Al cerrar' ]]; then
    sleep 3; [[ $(version "$app") == 1 ]] || falla 'Instaló antes de cerrar'
    # Flutter responde "cancelado" al sistema, le pregunta a la app y entonces se cierra.
    osascript -e 'quit app "sicam"' 2>/dev/null || true
    esperar 20 cerrada || falla 'No se cerró'
  fi
  esperar 90 es_nueva || falla 'No se instaló la versión nueva'
  [[ $(cat "$datos/Documents/prueba.txt") == guardado ]] || falla 'Se perdió lo guardado'
  codesign --verify --deep --strict "$app"
}
echo 'Actualizar ahora: se instala y se vuelve a abrir'
probar 'Actualizar ahora'
esperar 30 pgrep -x sicam >/dev/null || falla 'No se volvió a abrir'
pkill -x sicam; esperar 20 cerrada

echo 'Al cerrar: se instala al salir'
defaults delete "$datos/Library/Preferences/mx.sicam.app" SULastCheckTime 2>/dev/null || true
probar 'Al cerrar'
echo 'Listo'
