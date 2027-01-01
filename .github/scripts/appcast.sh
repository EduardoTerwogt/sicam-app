#!/usr/bin/env bash
# Escribe la lista que lee la app de Mac para saber si hay versión nueva.
#   appcast.sh <número> <enlace del zip> <firma que da sign_update>
set -euo pipefail
cat <<X
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>SICAM</title>
    <item>
      <title>0.1.$1</title>
      <sparkle:version>$1</sparkle:version>
      <sparkle:shortVersionString>0.1.$1</sparkle:shortVersionString>
      <enclosure url="$2" $3 type="application/octet-stream"/>
    </item>
  </channel>
</rss>
X
