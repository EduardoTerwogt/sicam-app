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

select pg_temp.entrar('operador');
select is(pg_temp.pendientes(), 'SIC801 SIC802', 'VEN-2: lo que el operador ve pendiente antes');
select throws_ok($$select cancelar('SIC802', array[md5('SIC802pala')::uuid])$$, '42501',
  'No tienes permiso para cancelar', 'VEN-2: el operador no puede cancelar');
select throws_ok($$insert into cancelaciones (folio_id, partida_id)
  values (md5('SIC802')::uuid, md5('SIC802pala')::uuid)$$, '42501', null, 'VEN-2: tampoco directo en la tabla');
select pg_temp.entrar('desactivado');
select throws_ok($$select cancelar('SIC802', array[md5('SIC802pala')::uuid])$$, '42501', null,
  'VEN-2: un usuario desactivado tampoco');

select pg_temp.entrar('vendedor');
select throws_ok(format('select cancelar(%L, %L)', folio, productos), 'P0001', mensaje, 'VEN-2: ' || mensaje)
from (values
  ('SIC999', array[md5('SIC802pala')::uuid], 'No existe el folio'),
  ('SIC802', array[md5('SIC802pala')::uuid, md5('SIC801cemento')::uuid], 'Un producto no es de este folio'),
  ('SIC802', null, 'Un producto no es de este folio'),
  ('SIC801', array[md5('SIC801cemento')::uuid, md5('SIC801flete')::uuid], 'Un producto ya se entregó. Regresa y revisa qué falta.')) x (folio, productos, mensaje);
select is(pg_temp.estado('SIC802pala') || ' ' || pg_temp.estado('SIC801cemento'), '4/0/0/4/true 12/5/0/7/true',
  'VEN-2: si algo falla no cancela nada');

-- Un producto.
select cancelar('SIC802', array[md5('SIC802pala')::uuid]) from generate_series(1, 2);
select is(pg_temp.estado('SIC802pala'), '4/0/4/0/false', 'VEN-2: cancela un producto');
select is(pg_temp.estado('SIC802disco'), '10/0/0/10/true', 'VEN-2: los demás siguen pendientes');
select results_eq($$select cantidad, creado_por, creado_en from cancelaciones where folio_id = md5('SIC802')::uuid$$,
  $$values (4::numeric, md5('vendedor')::uuid, now())$$, 'VEN-2: queda quién y cuándo, y repetirlo no lo duplica');

-- El resto del folio, sin entregas.
select cancelar('SIC802', array[md5('SIC802pala')::uuid, md5('SIC802disco')::uuid], md5('todo')::uuid);
select is((select estatus from folios_estado where folio = 'SIC802'), 'Cancelado', 'VEN-2: cancela el folio');

-- Con una parte entregada: 5 de 12 cementos.
select cancelar('SIC801', array[md5('SIC801cemento')::uuid, md5('SIC801varilla')::uuid]) from generate_series(1, 2);
select is(pg_temp.estado('SIC801cemento'), '12/5/7/0/false', 'VEN-2: solo cancela lo que falta; lo entregado queda');
select is(pg_temp.estado('SIC801varilla'), '20/0/20/0/false', 'VEN-2: se suma a lo cancelado antes');
select is(pg_temp.estado('SIC801flete'), '-/0/0/-/false', 'VEN-2: lo ya entregado sin cantidad no cambia');
select is((select estatus from folios_estado where folio = 'SIC801'), 'Entregado', 'VEN-2: queda entregado');

select results_eq('select folio from finales join folios f on f.id = folio_id', $$values ('SIC801')$$,
  'VEN-2, CIE-2: pide el final solo del que tuvo entregas');
select pg_temp.entrar('operador');
select is(pg_temp.pendientes(), null, 'VEN-2: lo cancelado sale de los pendientes del operador');

-- Deshacer una cancelación: vuelve a estar pendiente lo que se canceló junto, nada más.
select pg_temp.entrar('vendedor');
select reactivar('SIC802', md5('todo')::uuid) from generate_series(1, 2);
select is(pg_temp.estado('SIC802disco') || ' ' || pg_temp.estado('SIC802pala'), '10/0/0/10/true 4/0/4/0/false',
  'VEN-2: deshacer reactiva solo lo de esa vez, y repetirlo no falla');
select is((select count(*)::int from cancelaciones where partida_id = md5('SIC802disco')::uuid and reactivada_por = md5('vendedor')::uuid), 1,
  'VEN-2: la cancelación se conserva, con quién la deshizo');
select throws_ok($$select reactivar('SIC801', md5('ajena')::uuid)$$, 'P0001', 'No existe esa cancelación', 'VEN-2: no inventa una');
select pg_temp.entrar('operador');
select throws_ok($$select reactivar('SIC802', md5('todo')::uuid)$$, '42501', null, 'VEN-2: el operador no puede reactivar');

select * from finish();
rollback;
