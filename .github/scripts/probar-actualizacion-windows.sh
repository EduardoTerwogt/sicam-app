#!/usr/bin/env bash
# Comprueba en Windows que la versión anterior pasa a la nueva al aceptar el aviso.
#   probar-actualizacion-windows.sh <instalador anterior> <instalador nuevo> <número nuevo> <clave buena>
# La anterior es la 1, con la clave de un solo uso y este servidor local.
set -euo pipefail
firmar=$(dirname "$0")/firmar.sh
anterior=$1 nuevo=$2 numero=$3 buena=$4
app="$LOCALAPPDATA/Programs/SICAM/sicam.exe"
t=$(mktemp -d)
trap 'kill %1 2>/dev/null || true' EXIT

ps() { powershell -NoProfile -Command "$1"; }
version() { ps "(Get-Item '$app').VersionInfo.ProductVersion" | tr -d '\r' | sed 's/.*+//'; }
publicar() { "$firmar" appcast "$t/sicam-windows.exe" "$numero" http://localhost:8123/sicam-windows.exe /SILENT < "$1" > "$t/appcast-windows.xml"; }
instalar_anterior() {
  ps "Stop-Process -Name sicam -Force -ErrorAction SilentlyContinue; Remove-Item HKCU:\\Software\\SICAM -Recurse -ErrorAction SilentlyContinue; exit 0"
  # Sin -Wait: esperaría también a la app, que el instalador deja abierta.
  ps "(Start-Process -PassThru '$(cygpath -w "$anterior")' '/VERYSILENT','/SUPPRESSMSGBOXES').WaitForExit()"
  [[ $(version) == 1 ]] || falla 'No se instaló la anterior'
}
pulsar() { # <texto del botón>. Falla si no está. Por mensaje: PowerShell no lo reconoce como botón.
  BOTON=$1 ps 'Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
    Add-Type -Namespace W -Name U -MemberDefinition "[DllImport(`"user32.dll`")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);"
    $todo = [Windows.Automation.Condition]::TrueCondition
    $botones = [Windows.Automation.AutomationElement]::RootElement.FindAll("Children", $todo) |
      Where-Object { (Get-Process -Id $_.Current.ProcessId).ProcessName -eq "sicam" } |
      ForEach-Object { $_.FindAll("Descendants", $todo) } |
      Where-Object { $_.Current.ClassName -eq "Button" -and $_.Current.Name -like "*$env:BOTON*" -and $_.Current.IsEnabled -and -not $_.Current.IsOffscreen }
    if (-not $botones) { exit 1 }
    if (-not [W.U]::PostMessage(@($botones)[0].Current.NativeWindowHandle, 0xF5, 0, 0)) { exit 1 }' >"$t/aviso" 2>&1
}
instalar() { pulsar 'Instalar actualiz'; }
esperar() { # <segundos> <orden...>
  local fin=$((SECONDS + $1)); shift
  until "$@"; do ((SECONDS < fin)) || return 1; sleep 2; done
}
abierta() { ps 'if (-not (Get-Process sicam -ErrorAction SilentlyContinue)) { exit 1 }'; }
es_nueva() { [[ $(version) == "$numero" ]]; }
falla() {
  echo "::error::$1"; cat "$t/aviso" "$t/web.log" || true
  mkdir -p build/capturas
  ps "Add-Type -AssemblyName System.Windows.Forms,System.Drawing
    \$b = [Windows.Forms.Screen]::PrimaryScreen.Bounds; \$i = New-Object Drawing.Bitmap \$b.Width,\$b.Height
    [Drawing.Graphics]::FromImage(\$i).CopyFromScreen(0,0,0,0,\$b.Size); \$i.Save('build/capturas/actualizar.png')" || true
  exit 1
}

cp "$nuevo" "$t/sicam-windows.exe"
python -m http.server 8123 --bind localhost --directory "$(cygpath -w "$t")" > "$t/web.log" 2>&1 &
head -c 32 /dev/urandom | base64 > "$t/ajena"

echo 'Con una firma ajena, no se instala'
publicar "$t/ajena"
instalar_anterior
esperar 60 instalar || falla 'No avisó de la versión nueva'
esperar 30 grep -q 'GET /sicam-windows.exe' "$t/web.log" || falla 'No la descargó'
! esperar 10 instalar || falla 'Ofreció instalar una versión con firma ajena'
[[ $(version) == 1 ]] || falla 'Instaló una versión con firma ajena'

echo 'Al aceptar: se instala y se vuelve a abrir'
publicar "$buena"
instalar_anterior
esperar 60 instalar || falla 'No avisó de la versión nueva'
esperar 60 instalar || falla 'No quedó lista para instalar'
esperar 10 pulsar Yes || falla 'No pidió confirmar antes de cerrar' # El Windows de GitHub está en inglés.
esperar 60 es_nueva || falla 'No se instaló la versión nueva'
esperar 30 abierta || falla 'No se volvió a abrir'
echo 'Listo'
