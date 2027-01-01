-- VEN-2: cancelar un folio o un producto, con los datos inventados de seed.sql.
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.entrar(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', md5(quien)::uuid, 'role', 'authenticated',
    'iss', 'https://prueba.supabase.co/auth/v1')::text, true),
    set_config('role', 'authenticated', true)
$$;
create function pg_temp.estado(partida text) returns text language sql as $$
  select concat_ws('/', coalesce(pedido::text, '-'), entregado, cancelado, coalesce(falta::text, '-'), pendiente::text)
  from partidas_estado where partida_id = md5(partida)::uuid
$$;
create function pg_temp.pendientes() returns text language sql as $$
  select string_agg(f ->> 'folio', ' ' order by f ->> 'folio') from jsonb_array_elements(datos_sin_senal() -> 'folios') f
  where jsonb_path_exists(f, '$.partidas[*] ? (@.pendiente == true)')
$$;
grant execute on function pg_temp.entrar(text), pg_temp.estado(text), pg_temp.pendientes() to authenticated;

-- Lo que manda la app: cada partida con sus piezas, o sin ellas.
create function pg_temp.piezas(variadic de text[]) returns jsonb language sql as $$
  select jsonb_agg(jsonb_build_object('partida', md5(split_part(x, ' ', 1))::uuid,
    'cantidad', nullif(split_part(x, ' ', 2), '')::numeric)) from unnest(de) x
$$;
create function pg_temp.total(de text) returns numeric language sql as $$ select total from buscar_folios(de) where folio = de $$;
grant execute on function pg_temp.piezas(text[]), pg_temp.total(text) to authenticated;

select pg_temp.entrar('operador');
select is(pg_temp.pendientes(), 'SIC801 SIC802', 'VEN-2: lo que el operador ve pendiente antes');
select throws_ok($$select cancelar('SIC802', pg_temp.piezas('SIC802pala 1'), md5('a')::uuid)$$, '42501',
  'No tienes permiso para cancelar', 'VEN-2: el operador no puede cancelar');
select throws_ok($$insert into cancelaciones (folio_id, partida_id)
  values (md5('SIC802')::uuid, md5('SIC802pala')::uuid)$$, '42501', null, 'VEN-2: tampoco directo en la tabla');
select pg_temp.entrar('desactivado');
select throws_ok($$select cancelar('SIC802', pg_temp.piezas('SIC802pala 1'), md5('a')::uuid)$$, '42501', null,
  'VEN-2: un usuario desactivado tampoco');

select pg_temp.entrar('vendedor');
select throws_ok(format('select cancelar(%L, %L, md5(''a'')::uuid)', folio, piezas), 'P0001', mensaje, 'VEN-2: ' || caso)
from (values
  ('SIC999', pg_temp.piezas('SIC802pala 1'), 'No existe el folio', 'no existe el folio'),
  ('SIC802', pg_temp.piezas('SIC802pala 1', 'SIC801cemento 1'), 'Un producto no es de este folio', 'es de otro folio'),
  ('SIC802', null, 'Elige qué cancelar', 'nada elegido'),
  ('SIC802', pg_temp.piezas('SIC802pala 5'), 'Lo que falta entregar ya cambió. Revisa qué cancelar.', 'más de lo que falta'),
  ('SIC802', pg_temp.piezas('SIC802pala 3', 'SIC802pala 3'), 'Lo que falta entregar ya cambió. Revisa qué cancelar.', 'más, en dos partes'),
  ('SIC802', pg_temp.piezas('SIC802pala 0'), 'Lo que falta entregar ya cambió. Revisa qué cancelar.', 'cero piezas'),
  ('SIC802', pg_temp.piezas('SIC802pala'), 'Lo que falta entregar ya cambió. Revisa qué cancelar.', 'sin decir cuántas'),
  ('SIC801', pg_temp.piezas('SIC801cemento 8'), 'Lo que falta entregar ya cambió. Revisa qué cancelar.', 'lo entregado'),
  ('SIC801', pg_temp.piezas('SIC801flete'), 'Lo que falta entregar ya cambió. Revisa qué cancelar.', 'lo entregado sin cantidad')
) x (folio, piezas, mensaje, caso);
select is(pg_temp.estado('SIC802pala') || ' ' || pg_temp.estado('SIC801cemento'), '4/0/0/4/true 12/5/0/7/true',
  'VEN-2: si algo falla no cancela nada');

-- Unas piezas.
select is(pg_temp.total('SIC802'), 720::numeric, 'VEN-2: el total antes');
select cancelar('SIC802', pg_temp.piezas('SIC802pala 1'), md5('una')::uuid) from generate_series(1, 2);
select is(pg_temp.estado('SIC802pala'), '4/0/1/3/true', 'VEN-2: cancela unas piezas, y repetirlo no cancela de más');
select is(pg_temp.total('SIC802'), 540::numeric, 'VEN-2: el total se ajusta');
select ok(datos_cotizacion('SIC802') @> '{"total": 720}', 'VEN-2: el PDF sigue siendo el de lo cotizado');
select is((select count(*)::int from versiones where folio_id = md5('SIC802')::uuid), 1, 'VEN-2: sin otra versión');
select results_eq($$select cantidad, creado_por, creado_en from cancelaciones where folio_id = md5('SIC802')::uuid$$,
  $$values (1::numeric, md5('vendedor')::uuid, now())$$, 'VEN-2: queda quién y cuándo');
select is(abrir_folio('SIC802') -> 'cancelaciones', jsonb_build_array(jsonb_build_object('clave', md5('una')::uuid,
  'quien', (select nombre from usuarios where id = md5('vendedor')::uuid), 'fecha', fecha_corta(now()), 'productos',
  jsonb_build_array(jsonb_build_object('partida', md5('SIC802pala')::uuid, 'nombre', 'PALA CUADRADA', 'cantidad', 1)))),
  'VEN-2: el folio lo dice');
select is(jsonb_path_query_first(abrir_folio('SIC802'), '$.pendientes[*] ? (@.nombre == "PALA CUADRADA")') - 'partida',
  '{"nombre": "PALA CUADRADA", "falta": 3, "unitario": 180}', 'VEN-2: y cuánto más se puede cancelar');

-- El resto del folio, sin entregas.
select cancelar('SIC802', pg_temp.piezas('SIC802pala 3', 'SIC802disco 10'), md5('todo')::uuid);
select is((select estatus from folios_estado where folio = 'SIC802'), 'Cancelado', 'VEN-2: cancela el folio');
select is(pg_temp.total('SIC802'), 0::numeric, 'VEN-2: un folio cancelado vale cero');

-- Con una parte entregada, 10% de descuento e IVA: 5 de 12 cementos.
select is(pg_temp.total('SIC801'), round((12 * 200 + 12 * 150) * 0.9 * 1.16, 2), 'VEN-2: ya sin lo cancelado antes');
select cancelar('SIC801', pg_temp.piezas('SIC801cemento 7', 'SIC801varilla 12'), md5('801')::uuid);
select is(pg_temp.estado('SIC801cemento'), '12/5/7/0/false', 'VEN-2: lo entregado queda');
select is(pg_temp.estado('SIC801varilla'), '20/0/20/0/false', 'VEN-2: se suma a lo cancelado antes');
select is(pg_temp.estado('SIC801flete'), '-/0/0/-/false', 'VEN-2: lo ya entregado sin cantidad no cambia');
select is((select estatus from folios_estado where folio = 'SIC801'), 'Entregado', 'VEN-2: queda entregado');
select is(pg_temp.total('SIC801'), round((5 * 200) * 0.9 * 1.16, 2), 'VEN-2: el descuento en porcentaje se recalcula');

select results_eq('select folio from finales join folios f on f.id = folio_id', $$values ('SIC801')$$,
  'VEN-2, CIE-2: pide el final solo del que tuvo entregas');
select pg_temp.entrar('operador');
select is(pg_temp.pendientes(), null, 'VEN-2: lo cancelado sale de los pendientes del operador');

-- Reactivar: vuelve a estar pendiente lo que se canceló junto, nada más.
select pg_temp.entrar('vendedor');
select reactivar('SIC802', array[md5('todo')::uuid]) from generate_series(1, 2);
select is(pg_temp.estado('SIC802disco') || ' ' || pg_temp.estado('SIC802pala'), '10/0/0/10/true 4/0/1/3/true',
  'VEN-2: reactiva solo lo de esa vez, y repetirlo no falla');
select is((select count(*)::int from cancelaciones where partida_id = md5('SIC802disco')::uuid and reactivada_por = md5('vendedor')::uuid), 1,
  'VEN-2: la cancelación se conserva, con quién la deshizo');
select is(pg_temp.total('SIC802'), 540::numeric, 'VEN-2: y el total regresa');
select throws_like($$select cancelar('SIC802', pg_temp.piezas('SIC802pala 3', 'SIC802disco 10'), md5('todo')::uuid)$$,
  'Alguien ya reactivó%', 'VEN-2: si llega tarde la repetición de algo ya reactivado, no dice que canceló');

-- Se entrega con otra versión en uso, y se vuelve a la que tenía lo cancelado.
select cancelar('SIC802', pg_temp.piezas('SIC802pala 2'), md5('dos')::uuid);
select guardar_version('SIC802', md5('v2')::uuid, d ->> 'marca', (d - 'marca' - 'version' - 'folio') || jsonb_build_object(
  'partidas', jsonb_build_array(jsonb_path_query_first(d, '$.partidas[*] ? (@.nombre == "PALA CUADRADA")') || '{"cantidad": 4}')))
  from folio_por_modificar('SIC802') d;
reset role;
insert into entregas (id, folio_id, entregada_en) values (md5('entre')::uuid, md5('SIC802')::uuid, now());
insert into entrega_partidas values (md5('SIC802')::uuid, md5('entre')::uuid, md5('SIC802pala')::uuid, 2);
select pg_temp.entrar('vendedor');
select usar_version('SIC802', md5('SIC802-v1')::uuid, md5('v2')::uuid);
select is(pg_temp.estado('SIC802pala') || ' ' || pg_temp.total('SIC802'), '4/2/2/0/false 360.00',
  'VEN-2, COT-8: lo entregado mientras tanto se cobra y ya no está cancelado');
-- La de antes no tiene clave.
select reactivar('SIC804', array(select (c ->> 'clave')::uuid from jsonb_array_elements(abrir_folio('SIC804') -> 'cancelaciones') c));
select is((select estatus from folios_estado where folio = 'SIC804'), 'Pendiente', 'VEN-2: reactiva un folio entero');
select throws_ok($$select reactivar('SIC801', array[md5('ajena')::uuid])$$, 'P0001', 'No existe esa cancelación', 'VEN-2: no inventa una');
select pg_temp.entrar('operador');
select throws_ok($$select reactivar('SIC802', array[md5('todo')::uuid])$$, '42501', null, 'VEN-2: el operador no puede reactivar');

select * from finish();
rollback;
