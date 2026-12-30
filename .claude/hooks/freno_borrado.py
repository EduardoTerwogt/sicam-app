"""Pide confirmación antes de borrar datos en la base de Supabase.

Revisa el SQL enviado a Supabase, los comandos de terminal contra una base remota y
las migraciones que se van a subir, porque al llegar a main se aplican solas.
La base temporal de las pruebas (localhost) pasa sin preguntar.
"""

import json
import re
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]

BORRA = re.compile(
    r"\bDROP\s+(TABLE|SCHEMA|DATABASE|COLUMN|OWNED|TYPE|DOMAIN|EXTENSION)\b"
    r"|\bALTER\s+TABLE\b[^;]*\bDROP\s+(?!(?:CONSTRAINT|DEFAULT|NOT|IDENTITY|EXPRESSION)\b)[\w\"]"
    r"|\bTRUNCATE\b|\bDELETE\s+FROM\b|\bTHEN\s+DELETE\b",
    re.I,
)
RESET_REMOTO = re.compile(
    r"\bsupabase\s+db\s+reset\b[^\n;|&]*--(linked|db-url)"
    r"|\bsupabase\b[^\n;|&]*--(linked|db-url)[^\n;|&]*\bdb\s+reset\b"
    r"|\bsupabase\s+projects\s+delete\b"
)
SUBE = re.compile(r"\bgit\b[^\n;|&]*\bpush\b|\bsupabase\b[^\n;|&]*\b(db\s+push|migration\s+up)\b")
# Solo es local si el servidor va justo después de psql.
PSQL_LOCAL = re.compile(
    r"\bpsql\s+(-h\s*|--host[=\s]|[\"']?postgres(ql)?://([^\s\"'/]*@)?)(localhost|127\.0\.0\.1)\b"
)
# $$...$$ y "..." se conservan: pueden llevar código o nombres, y un apóstrofo dentro no abre un texto.
TEXTO_O_COMENTARIO = re.compile(
    r"""(\$(\w*)\$.*?\$\2\$|"[^"]*"|\bE'(?:[^'\\]|\\.|'')*'|'(?:[^']|'')*')|/\*.*?\*/|--[^\n]*""", re.S | re.I
)


def borra(sql):
    # Con EXECUTE o cron.schedule, lo que va entre comillas también se ejecuta.
    ejecuta = re.search(r"\bEXECUTE\b|\bcron\.schedule", sql, re.I)
    return BORRA.search(TEXTO_O_COMENTARIO.sub(lambda m: m[1] if m[1] and (ejecuta or m[1][0] in '$"') else " ", sql))


def textos(valor):
    if isinstance(valor, str):
        return valor
    if isinstance(valor, dict):
        valor = valor.values()
    return "\n".join(map(textos, valor)) if hasattr(valor, "__iter__") else ""


def git(carpeta, *args):
    return subprocess.run(["git", *args], cwd=carpeta, capture_output=True, text=True, check=True).stdout


def migraciones_nuevas(cwd):
    """SQL de las migraciones que aún no están en main, aunque falte hacerles commit."""
    raices = {REPO}
    try:
        raices.add(Path(git(cwd or ".", "rev-parse", "--show-toplevel").strip()).resolve())
    except (subprocess.CalledProcessError, OSError):
        pass  # La terminal puede estar fuera de un repositorio.
    nuevas = []
    for raiz in raices:
        try:
            en_main = git(raiz, "ls-tree", "-r", "--name-only", "origin/main", "supabase/migrations").splitlines()
        except subprocess.CalledProcessError:
            en_main = []  # Sin origin/main se revisan todas.
        nuevas += [a.read_text(encoding="utf-8") for a in (raiz / "supabase/migrations").glob("*.sql")
                   if f"supabase/migrations/{a.name}" not in en_main]
    return "\n".join(nuevas)


def psql_borra(comando, cwd):
    """El SQL de psql va entre comillas o en un archivo; si el archivo no se puede leer, se pregunta."""
    if BORRA.search(comando):
        return True
    for cita, simple in re.findall(r"(?:\s-f\s*|--file[=\s]\s*|<\s*)(?:[\"']([^\"']+)[\"']|([^\s;|&<>\"']+))", comando):
        try:
            if borra((Path(cwd or ".") / (cita or simple)).read_text(encoding="utf-8")):
                return True
        except (OSError, UnicodeDecodeError):
            return True
    return False


def motivo(datos):
    entrada, cwd = datos["tool_input"], datos.get("cwd")
    if datos["tool_name"] != "Bash":
        return "este SQL borra datos" if borra(textos(entrada)) else None
    comando = entrada["command"].replace("\\\n", " ")
    if RESET_REMOTO.search(comando):
        return "este comando borra la base remota"
    if re.search(r"\bpsql\b", PSQL_LOCAL.sub("", comando)) and psql_borra(comando, cwd):
        return "este comando puede borrar datos"
    if "supabase/migrations" in comando and BORRA.search(comando):
        return "una migración nueva borra datos"
    if SUBE.search(comando) and borra(migraciones_nuevas(cwd)):
        return "una migración nueva borra datos"
    return None


if __name__ == "__main__":
    try:
        razon = motivo(json.load(sys.stdin))
    except (KeyError, ValueError, TypeError):
        razon = "no se pudo leer la instrucción"
    if razon:
        print(json.dumps({"hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": "ask",
            "permissionDecisionReason": f"Freno de SICAM: {razon}. Los datos nunca se borran sin el sí de Lalo.",
        }}))
