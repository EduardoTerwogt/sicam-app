"""Prueba del freno: python3 .claude/hooks/prueba_freno.py"""
import json,shutil,subprocess,tempfile
from pathlib import Path
# Copia aparte: el resultado no debe depender de las migraciones de este repositorio.
R=tempfile.mkdtemp()
shutil.copytree(Path(__file__).parent,R+"/.claude/hooks")
def run(tool,inp,cwd=R):
    r=subprocess.run(["python3",R+"/.claude/hooks/freno_borrado.py"],input=json.dumps({"tool_name":tool,"tool_input":inp,"cwd":cwd}),capture_output=True,text=True)
    assert r.returncode==0,r.stderr
    return "ask" in r.stdout
S="mcp__Supabase__execute_sql"; B="Bash"
X=tempfile.mkdtemp()+"/x.sql"
open(X,"w").write("truncate folios;")
C=[(S,{"query":"delete from folios"},1),(S,{"query":"DROP\nTABLE x"},1),(S,{"query":"alter table a drop column b"},1),(S,{"query":"alter table a drop b"},1),
(S,{"query":"select 1 -- delete from x"},0),(S,{"query":"insert into a values ('drop table')"},0),(S,{"query":"alter table a drop constraint c"},0),(S,{"query":"-- nota\ndelete from x"},1),(S,{"query":"drop policy p on a"},0),
(B,{"command":"psql $URL -c 'delete from folios'"},1),(B,{"command":"psql -h localhost -c 'delete from folios'"},0),(B,{"command":"psql $URL -f "+X},1),
(B,{"command":"supabase db reset"},0),(B,{"command":"supabase db reset --linked"},1),(B,{"command":"git push -u origin HEAD"},0),(S,{"query":"\tDELETE FROM folios"},1),(S,{"query":"DROP\tTABLE x"},1),
(S,{"query":"insert into a values ('x--y'); delete from folios"},1),
(S,{"query":"do $$ begin execute 'drop table folios'; end $$"},1),
(S,{"query":"select cron.schedule('x','0 9 * * *','delete from folios')"},1),
(B,{"command":"psql -h localhost -f a.sql && psql $URL -c 'delete from folios'"},1),
(B,{"command":"psql $URL -f 'no existe.sql'"},1),(B,{"command":"psql $URL -c 'select 1'"},0),
(B,{"command":"supabase db reset \\\n --linked"},1),(B,{"command":"supabase db push"},0),(B,{"command":"ls"},0),(B,{},1)]
C+=[(S,{"query":q},1) for q in ["alter table c drop nota","alter table c drop notas","alter table c drop \"Notas\"","alter table c drop constraint x, drop default_precio",
"comment on table f is $$Lalo's$$; drop table f; select 'x'","select E'it\\'s'; drop table f; select 'x'","create table \"a'b\"(i int); drop table f; select 'x'",
"drop type t cascade","drop domain t cascade","drop extension t cascade","merge into f using g on true when matched then delete"]]
C+=[(S,{"query":q},0) for q in ["alter table a alter b drop not null","alter table a alter b drop default","insert into a values (E'it\\'s; drop table f')","create table \"a'b\"(i int)"]]
fallan=[c for c in C if run(c[0],c[1])!=bool(c[2])]
assert not fallan,fallan
d=tempfile.mkdtemp();o=tempfile.mkdtemp()
sh=lambda c:subprocess.run(c,shell=True,cwd=d,check=True,capture_output=True)
sh(f"git init -q --bare {o}; git init -q -b main .; git config user.email a@b; git config user.name a; git commit -q --allow-empty -m a; git remote add origin {o}; git push -q origin main; git checkout -q -b r; mkdir -p supabase/migrations; echo 'create table a(id int);' > supabase/migrations/1.sql")
todo={"command":"git add . && git commit -m x && git push"}
assert not run(B,todo,d)
sh("echo 'drop table a;' > supabase/migrations/2.sql")
assert run(B,todo,d)
assert run(B,{"command":"supabase db push"},d)
sh("git add .; git commit -qm c; git push -q origin r:main; git fetch -q")
assert not run(B,todo,d) # Ya está en main: no vuelve a preguntar.

# Freno en GitHub (freno_pr.py)
from freno_pr import autorizado, codigo_de, migraciones_que_borran
sh("git checkout -q main; git reset -q --hard origin/main; echo 'create table b(id int);' > supabase/migrations/3.sql; git add .; git commit -qm d")
assert not migraciones_que_borran(d)  # Las que ya estaban en main no cuentan.
sh("echo 'truncate b;' > supabase/migrations/4.sql; echo 'delete from b;' >> supabase/migrations/3.sql; git add .; git commit -qm e")
borran = migraciones_que_borran(d)
assert set(borran) == {"supabase/migrations/3.sql", "supabase/migrations/4.sql"}
codigo = codigo_de(borran)
assert codigo != codigo_de({**borran, "supabase/migrations/4.sql": "truncate a;"})
lalo = {"author_association": "OWNER", "performed_via_github_app": None, "created_at": "1", "updated_at": "1", "body": f"Sí, borrar {codigo}"}
for cambio, vale in [({}, True), ({"body": f"si borrar {codigo}.\n"}, True), ({"body": f"`Sí,  borrar {codigo}`!"}, True), ({"body": f"Si\u0301 borrar {codigo}"}, True),
                     ({"performed_via_github_app": {"slug": "claude"}}, False),
                     ({"updated_at": "2"}, False), ({"author_association": "COLLABORATOR"}, False),
                     ({"body": "Sí, borrar 00000000"}, False), ({"body": f"No quiero. Sí, borrar {codigo}"}, False)]:
    assert autorizado([{**lalo, **cambio}], codigo) == vale, cambio
print("Freno: todos los casos pasan")
