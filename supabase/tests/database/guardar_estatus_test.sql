-- CIE-3: cambiar el estatus de un equipo en renta.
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
create function pg_temp.guardar(clave text, cambio jsonb default '{}') returns void language sql as $$
  select guardar_estatus(md5(clave)::uuid, jsonb_build_object('folio', 'SIC805',
    'partida', md5('SIC805rotomartillo')::uuid, 'fecha', now() - interval '1 hour', 'estatus', 'Renovación') || cambio)
$$;
create function pg_temp.vigente() returns text language sql as $$
  select p ->> 'estatus' from jsonb_array_elements(datos_sin_senal() -> 'folios') f,
    jsonb_array_elements(f -> 'partidas') p where p ->> 'id' = md5('SIC805rotomartillo')::uuid::text
$$;
grant execute on all functions in schema pg_temp to authenticated;

select pg_temp.ser('operador');
select lives_ok($$select pg_temp.guardar('uno')$$, 'CIE-3: el operador cambia el estatus');
select is(pg_temp.vigente(), 'Renovación', 'CIE-3: lo recibe el celular');
select lives_ok($$select pg_temp.guardar('uno')$$, 'CIE-3: repetir el envío no falla');
select results_eq($$select registrado_en, creado_por from maquinaria_estatus
    where partida_id = md5('SIC805rotomartillo')::uuid$$,
  $$values (now() - interval '1 hour', md5('operador')::uuid)$$, 'CIE-3: ni lo duplica; guarda la hora real y quién');
select pg_temp.guardar('antes', jsonb_build_object('estatus', 'En obra', 'fecha', now() - interval '2 hours'));
select is(pg_temp.vigente(), 'Renovación', 'CIE-3: uno anterior que llega tarde no tapa al más reciente');
select pg_temp.guardar('adelantado', jsonb_build_object('estatus', 'En obra', 'fecha', now() + interval '1 day'));
select is((select max(registrado_en) from maquinaria_estatus), now(), 'CIE-3: una hora adelantada queda en la de ahora');

select is((select (p ->> 'estatus_en')::timestamptz from jsonb_array_elements(datos_sin_senal() -> 'folios') f,
    jsonb_array_elements(f -> 'partidas') p where p ->> 'id' = md5('SIC805rotomartillo')::uuid::text), now(),
  'CIE-3: el celular recibe desde cuándo vale');

select throws_ok(format('select pg_temp.guardar(''malo'', %L)', cambio), 'P0001', mensaje, 'CIE-3: ' || mensaje)
  from (values ('{"estatus": "Perdida"}'::jsonb, 'Falta el estatus'), ('{"estatus": null}', 'Falta el estatus'),
    ('{"fecha": null}', 'Falta la fecha'),
    ('{"folio": "SIC801"}', 'No es un equipo en renta de este folio'),
    (jsonb_build_object('folio', 'SIC801', 'partida', md5('SIC801cemento')::uuid),
      'No es un equipo en renta de este folio')) x (cambio, mensaje);

select pg_temp.ser('vendedor');
select lives_ok($$select pg_temp.guardar('vendedor')$$, 'CIE-3: el vendedor también');
select lives_ok($$select pg_temp.guardar('deshecho', jsonb_build_object('estatus', 'En obra', 'vigente', md5('adelantado')::uuid))$$,
  'CIE-3: deshace el último');
select results_eq($$select estatus from maquinaria_estatus where partida_id = md5('SIC805rotomartillo')::uuid
  order by registrado_en desc limit 1$$, array['En obra'], 'CIE-3: queda como el más reciente, aunque el reloj esté atrasado');
select throws_ok($$select pg_temp.guardar('tarde', jsonb_build_object('vigente', md5('adelantado')::uuid))$$, 'SIC02',
  'SIC805: el estatus cambió después. No se deshizo.', 'CIE-3: no pisa un cambio posterior');

select pg_temp.ser('desactivado');
select throws_ok($$select pg_temp.guardar('otro')$$, '42501', 'No tienes permiso para cambiar el estatus',
  'ADM-1: desactivado no cambia nada');

select * from finish();
rollback;
