"""Detiene en GitHub un PR cuyas migraciones borran datos, hasta tener el sí de Lalo.

Desde la nube, Claude publica con la cuenta de Lalo, pero GitHub marca esos comentarios
con la app que los envió. Solo vale un comentario del dueño, sin app y sin editar, con el código
de ese SQL: si el SQL cambia, cambia el código.
"""

import hashlib
import json
import os
import re
import subprocess
import sys

from freno_borrado import borra, git


def autorizado(comentarios, codigo):
    return any(
        c["author_association"] == "OWNER"
        and c["performed_via_github_app"] is None
        and c["created_at"] == c["updated_at"]
        and re.fullmatch(rf"\W*s(?:i\u0301?|í)\W+borrar\W+{codigo}\W*", c["body"], re.I)
        for c in comentarios
    )


def migraciones_que_borran(carpeta="."):
    """En un PR, GitHub revisa la unión con main: HEAD^1 es main."""
    nombres = git(carpeta, "diff", "--name-only", "-z", "--no-renames", "--diff-filter=d",
                  "HEAD^1", "HEAD", "--", "supabase/migrations").split("\0")
    sql = {n: git(carpeta, "show", f"HEAD:{n}") for n in nombres if n.endswith(".sql")}
    return {n: s for n, s in sql.items() if borra(s)}


def codigo_de(migraciones):
    return hashlib.sha256(json.dumps(migraciones, sort_keys=True).encode()).hexdigest()[:8]


if __name__ == "__main__":
    borran = migraciones_que_borran()
    if not borran:
        sys.exit(print("Ninguna migración nueva borra datos."))
    codigo = codigo_de(borran)
    ruta = f"repos/{os.environ['GITHUB_REPOSITORY']}/issues/{os.environ['PR']}/comments?per_page=100"
    paginas = json.loads(subprocess.run(["gh", "api", "--paginate", "--slurp", ruta],
                                        capture_output=True, text=True, check=True).stdout)
    if autorizado(sum(paginas, []), codigo):
        sys.exit(print(f"Lalo autorizó el borrado {codigo}."))
    print(f"::error::Estas migraciones borran datos: {', '.join(borran)}. Para autorizarlo, "
          f"Lalo escribe en este PR, desde GitHub, un comentario nuevo: Sí, borrar {codigo}")
    sys.exit(1)
