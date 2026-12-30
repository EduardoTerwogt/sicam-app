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
    r"\bDROP\s+(TABLE|SCHEMA|DATABASE|COLUMN|OWNED)\b"
    r"|\bALTER\s+TABLE\b[^;]*\bDROP\s+(?!CONSTRAINT|DEFAULT|NOT|IDENTITY|EXPRESSION)\w"
    r"|\bTRUNCATE\b|\bDELETE\s+FROM\b",
    re.I,
)
COMANDO = re.compile(
    r"\bsupabase\s+db\s+reset\b.*--(linked|db-url)|\bsupabase\s+projects\s+delete\b"
)


def git(carpeta, *args):
    return subprocess.run(["git", *args], cwd=carpeta, capture_output=True, text=True, check=True).stdout


def borra(sql):
    sql = re.sub(r"/\*.*?\*/|--[^\n]*", " ", sql, flags=re.S)
    return BORRA.search(re.sub(r"'(?:[^']|'')*'", "''", sql))


def migraciones_nuevas(cwd):
    """SQL de las migraciones que aún no están en main, aunque falte hacerles commit."""
    for carpeta in (cwd or ".", REPO):
        try:
            raiz = Path(git(carpeta, "rev-parse", "--show-toplevel").strip())
            en_main = git(raiz, "ls-tree", "-r", "--name-only", "origin/main", "supabase/migrations")
        except (subprocess.CalledProcessError, OSError):
            continue  # La terminal puede estar fuera del repositorio.
        nuevas = [a for a in (raiz / "supabase/migrations").glob("*.sql")
                  if f"supabase/migrations/{a.name}" not in en_main.splitlines()]
        return "\n".join(a.read_text(encoding="utf-8") for a in nuevas)
    return ""


def motivo(datos):
    entrada = datos["tool_input"]
    if datos["tool_name"] != "Bash":
        return "este SQL borra datos" if borra(json.dumps(entrada, ensure_ascii=False).replace("\\n", "\n")) else None
    comando = entrada["command"]
    if COMANDO.search(comando):
        return "este comando borra la base remota"
    if re.search(r"\bpsql\b", comando) and not re.search(r"localhost|127\.0\.0\.1", comando):
        # Con comillas no se quitan los textos: el SQL viene dentro de ellas.
        archivos = re.findall(r"(?:-f|--file=?|<)\s*([^\s;|&<>]+)", comando)
        sql = comando
        for archivo in archivos:
            try:
                sql += "\n" + open(archivo.strip("'\""), encoding="utf-8").read()
            except OSError:
                pass
        if BORRA.search(sql):
            return "este comando borra datos"
    if "supabase/migrations" in comando and BORRA.search(comando):
        return "una migración nueva borra datos"
    if re.search(r"\bgit\b[^\n;|&]*\bpush\b", comando) and borra(migraciones_nuevas(datos.get("cwd"))):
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
