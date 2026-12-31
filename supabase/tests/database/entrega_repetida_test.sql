-- ENT-7: si dos personas entregan lo mismo, se guardan ambas y se avisa.
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.ser(quien text) returns void language plpgsql as $$
begin
  perform set_config('role', 'postgres', true);
  perform set_config('request.jwt.claims',
    json_build_object('sub', md5(quien)::uuid, 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
end $$;
create function pg_temp.entregar(clave text, partidas jsonb) returns void language plpgsql as $$
begin
  insert into public.entregas (id, folio_id, entregada_en) values (md5(clave)::uuid, md5('SIC801')::uuid, now());
  insert into public.entrega_partidas
    select md5('SIC801')::uuid, md5(clave)::uuid, md5('SIC801' || key)::uuid, (value #>> '{}')::numeric
    from jsonb_each(partidas);
end $$;
grant execute on all functions in schema pg_temp to authenticated;

-- Faltan 7 cementos y 12 varillas, que además tienen 8 canceladas.
select pg_temp.entregar('primera', '{"cemento": 7, "varilla": 12}');
select is_empty($$select from avisos where tipo = 'entrega_repetida'$$, 'ENT-7: entregar lo pendiente no avisa');
select pg_temp.entregar('cancelada', '{"varilla": 5}');
select is_empty($$select from avisos where tipo = 'entrega_repetida'$$,
  'ENT-7: entregar algo cancelado no es repetirlo');

select pg_temp.entregar('segunda', '{"cemento": 7, "varilla": 4.5, "flete": null}');
select is((select count(*)::int from entregas where folio_id = md5('SIC801')::uuid), 4, 'ENT-7: se guardan todas');
select results_eq($$select para, detalle from avisos where tipo = 'entrega_repetida' order by para$$,
  $$values ('operador', '7 CEMENTO GRIS 50 KG, 1.5 VARILLA 3/8 12 M, FLETE'),
    ('total', '7 CEMENTO GRIS 50 KG, 1.5 VARILLA 3/8 12 M, FLETE')$$,
  'ENT-7: un aviso para cada quien, solo con lo que sobra');

create function pg_temp.avisos() returns jsonb language sql as $$ select datos_sin_senal() -> 'avisos' $$;
grant execute on function pg_temp.avisos() to authenticated;
select pg_temp.ser('operador');
select is(jsonb_array_length(pg_temp.avisos()), 1, 'ENT-7: el celular recibe solo el suyo');
select is(pg_temp.avisos() -> 0 ->> 'folio', 'SIC801', 'ENT-7: con su folio');
select set_config('test.suyo', pg_temp.avisos() -> 0 ->> 'id', true);
select pg_temp.ser('vendedor');
select atender_aviso(current_setting('test.suyo')::uuid);
select pg_temp.ser('operador');
select is(jsonb_array_length(pg_temp.avisos()), 1, 'ENT-7: el vendedor no atiende el del operador');
select atender_aviso(current_setting('test.suyo')::uuid);
select is(jsonb_array_length(pg_temp.avisos()), 0, 'ENT-7: atendido, ya no aparece');
select pg_temp.ser('vendedor');
select is(jsonb_array_length(pg_temp.avisos()), 1, 'ENT-7: el del vendedor sigue');
select pg_temp.ser('desactivado');
select throws_ok($$select atender_aviso(md5('x')::uuid)$$, '42501', 'No tienes permiso para atender avisos',
  'ADM-1: desactivado no atiende avisos');

select * from finish();
rollback;
