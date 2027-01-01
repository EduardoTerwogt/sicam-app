-- COT-10: el folio se aparta al empezar, con los datos inventados de seed.sql, y no deja nada.
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.como(quien text, consulta text) returns text language plpgsql as $$
declare resultado text;
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', md5(quien)::uuid, 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
  execute consulta into resultado;
  perform set_config('role', 'postgres', true);
  return resultado;
end $$;
create function pg_temp.apartar(clave text, quien text default 'vendedor') returns text language sql as
  $$select pg_temp.como(quien, format('select public.apartar_folio(%L)', md5(clave)::uuid))$$;
create function pg_temp.generar(clave text) returns text language sql as
  $$select pg_temp.como('vendedor', format('select public.guardar_cotizacion(%L, %L)', md5(clave)::uuid, '{
    "empresa": {"nombre": "GRUPO DEMO"}, "contacto": {"nombre": "X", "telefono": "1"}, "con_iva": true,
    "partidas": [{"nombre": "PALA CUADRADA", "cantidad": 1, "unitario": 180}]}'))$$;

select is(pg_temp.apartar('a'), 'SIC806', 'COT-10: aparta el siguiente');
select is(pg_temp.apartar('b'), 'SIC807', 'COT-10: otra persona recibe uno distinto');
select is((select count(distinct pg_temp.apartar('a')) from generate_series(1, 10)), 1::bigint,
  'COT-10: pedirlo diez veces da el mismo');
select is((select count(*) from folios_apartados), 2::bigint, 'COT-10: y no gasta otro');

select is((select count(*) from folios) + (select count(*) from folios_indice)
  + (select count(*) from folios_estado), 15::bigint, 'COT-10: apartado, no está en ninguna lista');
select is(pg_temp.como('vendedor', $$select string_agg(folio, ' ') from public.buscar_folios('SIC807') where folio = 'SIC807'$$),
  null, 'COT-10: ni en la búsqueda');
select is(pg_temp.como('operador', 'select count(*) from public.folios_apartados'), '0', 'COT-10: el operador no los ve');

select is(pg_temp.generar('b'), 'SIC807', 'COT-10: cada quien genera con el suyo, en cualquier orden');
select is(pg_temp.generar('sin apartar'), 'SIC808', 'COT-10: sin apartar, toma uno libre');
select is(pg_temp.generar('a'), 'SIC806', 'COT-10: el primero conserva el suyo');
select is(pg_temp.generar('a'), 'SIC806', 'COT-10: reintentar regresa el mismo');
select is(pg_temp.apartar('a'), null, 'COT-10: ya generada, no aparta');
select is(pg_temp.apartar('c'), 'SIC809', 'COT-10: sigue la serie');

select throws_ok(format('select pg_temp.apartar(%L, %L)', 'd', quien), '42501', 'No tienes permiso para cotizar',
  'ADM-1: no aparta: ' || quien) from unnest(array['operador', 'desactivado']) quien;

insert into folios_apartados (clave, numero) values (md5('999')::uuid, 999);
select is(pg_temp.apartar('e'), 'SIC1000', 'COT-10: de SIC999 pasa a SIC1000');

select * from finish();
rollback;
