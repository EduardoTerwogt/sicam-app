#!/usr/bin/env bash
# Usa la app como una persona, con una base temporal que se borra al terminar.
#   ./probar.sh                             todas las pruebas, en Linux
#   ./probar.sh macos                       en otro equipo: linux, macos, windows o el id de Android
#   ./probar.sh linux integration_test/acceso_test.dart    solo algunas
#   ./probar.sh compilar-android            deja lista la app de Android, sin abrirla
set -euo pipefail
cd "$(dirname "$0")"
equipo=${1:-linux}
pruebas=("${@:2}")
if [[ ${#pruebas[@]} == 0 ]]; then
  while read -r archivo; do pruebas+=("$archivo"); done < <(find integration_test -name '*_test.dart' | sort)
fi

base() {
  local supabase=(npx --yes supabase@2.122.1 stack)
  # Supabase no corre directo en Windows: corre en su Linux integrado (WSL).
  if [[ $equipo == windows ]]; then supabase=(wsl -u root -- "${supabase[@]}"); fi
  "${supabase[@]}" "$@" --stack pruebas
}

# Postgres no acepta correr como root.
crear_usuario='id supabase-postgres >/dev/null 2>&1 || useradd --system --user-group supabase-postgres'
export SUPABASE_EXPERIMENTAL_STACK=1 # La base sin Docker, que enciende en segundos.
if [[ $equipo == windows ]]; then
  export WSLENV=SUPABASE_EXPERIMENTAL_STACK:SUPABASE_NATIVE_POSTGRES_USER
  export SUPABASE_NATIVE_POSTGRES_USER=supabase-postgres
  wsl -u root -- sh -c "$crear_usuario"
  wsl -u root -- sleep 3600 >/dev/null 2>&1 & # Sin algo abierto, Windows apaga su Linux a media prueba.
elif [[ $EUID == 0 ]]; then
  export SUPABASE_NATIVE_POSTGRES_USER=supabase-postgres
  sh -c "$crear_usuario"
fi

abrir=()
if [[ $equipo == linux ]]; then
  if ! pkg-config --exists gtk+-3.0 || ! command -v xvfb-run >/dev/null || ! command -v ninja >/dev/null; then
    sudo apt-get update -qq
    sudo apt-get install -y -qq clang cmake ninja-build pkg-config libgtk-3-dev xvfb >/dev/null
  fi
  if [[ -z ${DISPLAY:-} ]]; then abrir=(xvfb-run -a); fi
fi

# Un solo programa con todas las pruebas: se compila una vez.
mkdir -p build
rm -rf build/capturas
{
  for i in "${!pruebas[@]}"; do echo "import '../${pruebas[i]}' as p$i;"; done
  echo 'void main() {'
  for i in "${!pruebas[@]}"; do echo "  p$i.main();"; done
  echo '}'
} >build/pruebas.dart

trap 'base destroy --yes >/dev/null 2>&1 || true' EXIT
base destroy --yes >/dev/null 2>&1 || true # Lo que haya dejado una corrida interrumpida.
base start --runtime native --eager -x realtime,storage,functions,studio,mail,analytics,pooler >/dev/null
base status --env >build/base.json

programa=(--target build/pruebas.dart --dart-define-from-file=build/base.json)
apk=build/app/outputs/flutter-apk/app-debug.apk
case $equipo in
  compilar-android)
    flutter build apk --debug --target-platform android-x64 "${programa[@]}"
    exit
    ;;
  linux | macos | windows) ;;
  *)
    adb -s "$equipo" reverse tcp:54321 tcp:54321
    if [[ ${CI:-} ]]; then programa+=(--use-application-binary "$apk"); fi
    ;;
esac
${abrir[@]+"${abrir[@]}"} flutter drive -d "$equipo" --driver test_driver/integration_test.dart "${programa[@]}"
