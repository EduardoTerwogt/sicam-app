#!/usr/bin/env bash
# Pasa a la compilación solo la base del secreto PUBLICAR. Una clave secreta quedaría dentro de la app.
set -euo pipefail
base=$(grep -E '^(API_URL=https://|PUBLISHABLE_KEY=sb_publishable_)' <<< "$PUBLICAR" | tr -d '\r' || true)
[[ $(cut -d= -f1 <<< "$base" | sort | xargs) == 'API_URL PUBLISHABLE_KEY' ]] || { echo '::error::Faltan datos en PUBLICAR'; exit 1; }
echo "$base" >> "$GITHUB_ENV"
