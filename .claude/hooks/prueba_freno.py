"""Prueba del freno: python3 .claude/hooks/prueba_freno.py"""
import json,subprocess,os
from pathlib import Path
R=str(Path(__file__).resolve().parents[2])
def run(tool,inp,cwd=R):
    r=subprocess.run(["python3",R+"/.claude/hooks/freno_borrado.py"],input=json.dumps({"tool_name":tool,"tool_input":inp,"cwd":cwd}),capture_output=True,text=True)
    assert r.returncode==0,r.stderr
    return "ask" in r.stdout
S="mcp__Supabase__execute_sql"; B="Bash"
import tempfile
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
fallan=[c for c in C if run(c[0],c[1])!=bool(c[2])]
assert not fallan,fallan
import tempfile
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
print("Freno: todos los casos pasan")
