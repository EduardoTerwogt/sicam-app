#!/usr/bin/env bash
# Comprueba en una Mac que la versión anterior pasa sola a la nueva.
#   probar-actualizacion.sh <app nueva>
# La "anterior" es la misma app con número 1, una clave de un solo uso y un servidor local.
set -euo pipefail
nueva=$1
firmar=$(dirname "$0")/firmar.sh
app=/Applications/sicam.app
datos=~/Library/Containers/mx.sicam.app/Data
t=$(mktemp -d)
trap 'kill %1 2>/dev/null || true' EXIT

version() { /usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$1/Contents/Info.plist"; }
publicar() { # <clave privada>
  "$firmar" appcast "$t/web/app.zip" "$(version "$nueva")" http://localhost:8123/app.zip \
    < "$1" > "$t/web/appcast.xml"
}
instalar_anterior() {
  # La actualización de antes sigue terminando después de abrir la app, y cerraría esta.
  esperar 60 sin_actualizador || falla 'La actualización de antes no terminó'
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
sin_actualizador() { ! pgrep -x 'Autoupdate|Updater' >/dev/null; }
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
head -c 32 /dev/urandom | base64 > "$t/buena"
head -c 32 /dev/urandom | base64 > "$t/ajena"
publica=$("$firmar" publica < "$t/buena")

echo 'Con una firma ajena, no se instala y la app lo dice'
publicar "$t/ajena"
instalar_anterior
esperar 90 pulsar Entendido || falla 'No avisó de la versión con firma ajena'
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
