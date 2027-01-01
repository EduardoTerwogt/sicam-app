#!/usr/bin/env bash
# Firma como lo pide Sparkle, con la clave privada que llega por la entrada.
#   firmar.sh publica          imprime la clave pública
#   firmar.sh appcast <archivo> <número> <su enlace> [opciones del instalador]   imprime la lista que lee la app
set -euo pipefail
abrir=openssl
[[ $(uname) != Darwin ]] || abrir=$(brew --prefix openssl@3)/bin/openssl # El de Mac no firma así.
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
# La clave son 32 bytes; lo de antes dice "Ed25519" a openssl.
{ printf '\x30\x2e\x02\x01\x00\x30\x05\x06\x03\x2b\x65\x70\x04\x22\x04\x20'; base64 -d; } > "$t/clave"

if [[ $1 == publica ]]; then
  "$abrir" pkey -inform DER -in "$t/clave" -pubout -outform DER | tail -c 32 | base64
  exit
fi
"$abrir" pkeyutl -sign -rawin -keyform DER -inkey "$t/clave" -in "$2" -out "$t/firma"
opciones=${5:+" sparkle:installerArguments=\"$5\""}
cat <<X
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>SICAM</title>
    <item>
      <title>0.1.$3</title>
      <sparkle:version>$3</sparkle:version>
      <sparkle:shortVersionString>0.1.$3</sparkle:shortVersionString>
      <enclosure url="$4" length="$(wc -c < "$2" | tr -d ' ')" type="application/octet-stream" sparkle:edSignature="$(base64 < "$t/firma" | tr -d '\n')"$opciones/>
    </item>
  </channel>
</rss>
X
