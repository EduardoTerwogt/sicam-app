-- ENT-7, VEN-1: cada equipo baja solo lo que cambió, y lo que se busca siempre está al día.
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();
set constraints all immediate; -- En la app se calcula al terminar de guardar.

create function pg_temp.ser(quien text) returns void language plpgsql as $$
begin
  perform set_config('role', 'postgres', true);
  perform set_config('request.jwt.claims',
    json_build_object('sub', md5(quien)::uuid, 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
end $$;
-- Un equipo: lo que tiene guardado y su huella.
create temp table equipo (huella text, llego jsonb);
insert into equipo values (null, null);
grant all on equipo to authenticated;
create function pg_temp.actualizar() returns text language plpgsql as $$
begin
  update equipo set llego = cambios_sin_senal(huella);
  update equipo set huella = llego ->> 'huella' where llego is not null;
  return (select case when llego is null then 'nada' else concat_ws(' ', case when (llego ->> 'parcial')::boolean then 'solo' else 'todo' end,
    (select string_agg(right(f ->> 'folio', 3) || case when f ? 'partidas' then '' else ' fuera' end, ' ' order by f ->> 'folio')
      from jsonb_array_elements(llego -> 'folios') f)) end from equipo);
end $$;
create function pg_temp.estatus(de text) returns text language sql as
  $$ select estatus from buscar_folios(de) where folio = de $$;
grant execute on all functions in schema pg_temp to authenticated;

-- Precios reconocibles, para comprobar que no viajan.
update partida_precios set unitario = 987654;
insert into costos (id, partida_id, unitario_sin_iva) values (gen_random_uuid(), md5('SIC801cemento')::uuid, 987654);

select pg_temp.ser('operador');
select is(pg_temp.actualizar(), 'todo 801 802 803 804 fuera 805', 'ENT-7: la primera vez, todo; lo cancelado sin productos');
select ok((select llego::text !~ '987654|precio|unitario|iva|descuento|total' from equipo), 'ADM-1: sin ningún precio ni costo');
create temp table completos as select jsonb_agg(jsonb_strip_nulls(f) order by f ->> 'folio') as folios
  from equipo, jsonb_array_elements(llego -> 'folios') f where f ? 'partidas';
select is((select folios from completos), (select jsonb_agg(jsonb_strip_nulls(f) order by f ->> 'folio')
  from jsonb_array_elements(datos_sin_senal() -> 'folios') f), 'ENT-7: lo mismo que recibía antes, sin lo vacío');
select is(pg_temp.actualizar(), 'nada', 'ENT-7: si nada cambió, no baja nada');

-- Cada cosa que mueve un folio.
create function pg_temp.mover(que text, sql text, esperado text) returns text language plpgsql as $$
begin
  perform pg_temp.ser('operador');
  perform pg_temp.actualizar();
  perform set_config('role', 'postgres', true);
  execute sql;
  perform pg_temp.ser('operador');
  return is(pg_temp.actualizar(), esperado, 'ENT-7: ' || que);
end $$;
select pg_temp.mover('una entrega baja solo su folio', $$with n as (insert into entregas (id, folio_id)
    values (md5('otra')::uuid, md5('SIC801')::uuid) returning id)
  insert into entrega_partidas (folio_id, entrega_id, partida_id, cantidad)
    select md5('SIC801')::uuid, md5('otra')::uuid, md5('SIC801cemento')::uuid, 7$$, 'solo 801');
select pg_temp.mover('un comprobante', $$insert into archivos (folio_id, entrega_id, tipo, ruta)
  values (md5('SIC801')::uuid, md5('otra')::uuid, 'comprobante', 'x.pdf')$$, 'solo 801');
select pg_temp.mover('una firma no cambia lo guardado', $$insert into archivos (folio_id, entrega_id, tipo, ruta)
  values (md5('SIC801')::uuid, md5('otra')::uuid, 'firma', 'x.png')$$, 'nada');
select pg_temp.mover('un costo', $$insert into costos (id, partida_id, unitario_sin_iva)
  values (gen_random_uuid(), md5('SIC805revolvedora')::uuid, 1)$$, 'solo 805');
select pg_temp.mover('el estatus de una máquina', $$insert into maquinaria_estatus (id, partida_id, estatus)
  values (gen_random_uuid(), md5('SIC805revolvedora')::uuid, 'Ya recolectada')$$, 'solo 805');
select pg_temp.mover('el nombre de una empresa, a todos sus folios',
  $$update empresas set nombre = 'OTRO NOMBRE' where nombre = 'CONSTRUCTORA EJEMPLO'$$, 'solo 801 804 fuera');
select pg_temp.mover('el teléfono del contacto',
  $$update contactos set telefono = '551' where nombre = 'ING. PRUEBA'$$,
  (select 'solo ' || string_agg(right(f.folio, 3) || case when f.folio = 'SIC804' then ' fuera' else '' end, ' ' order by f.folio)
    from folios f join versiones v on v.id = f.version_vigente_id join contactos c on c.id = v.contacto_id
    where c.nombre = 'ING. PRUEBA'));
select pg_temp.mover('un proveedor nuevo no baja folios', $$insert into proveedores (nombre) values ('NUEVO')$$, 'solo');
select pg_temp.mover('cancelar lo saca', $$insert into cancelaciones (folio_id, partida_id)
  select folio_id, partida_id from partidas_estado where folio_id = md5('SIC802')::uuid and pendiente$$, 'solo 802 fuera');

select ok((select not llego ? 'proveedores' from equipo), 'ENT-7: sin cambios en los proveedores, no los repite');
select pg_temp.mover('otro proveedor', $$insert into proveedores (nombre) values ('OTRO MÁS')$$, 'solo');
select ok((select llego -> 'proveedores' @> '[{"nombre": "OTRO MÁS"}]' from equipo), 'ENT-7: si cambian, sí llegan');

-- Lo que solo ve el vendedor: a él le avisa, sin decir qué fue; al operador, nada.
create function pg_temp.vender(que text, sql text) returns setof text language plpgsql as $$
declare del_operador text; del_vendedor text;
begin
  perform pg_temp.ser('operador');
  del_operador := cambios_sin_senal() ->> 'huella';
  perform pg_temp.ser('vendedor');
  del_vendedor := cambios_sin_senal() ->> 'huella';
  return next is(cambios_sin_senal(del_vendedor), null, 'VEN-1: sin cambios, nada: ' || que);
  perform set_config('role', 'postgres', true);
  execute sql;
  perform pg_temp.ser('vendedor');
  return next is(cambios_sin_senal(del_vendedor) -> 'folios', '[]', 'VEN-1: el vendedor se entera de ' || que);
  perform pg_temp.ser('operador');
  return next is(cambios_sin_senal(del_operador), null, 'ADM-1: el operador no se entera de ' || que);
end $$;
select pg_temp.vender('un precio', $$insert into partida_precios (version_id, partida_id, unitario)
  select r.version_id, r.partida_id, 1 from version_partidas r left join partida_precios p using (version_id, partida_id)
  where p.unitario is null and r.producto_id is not null limit 1$$);
select pg_temp.vender('un PDF final pedido', $$insert into finales (folio_id, servidor) values (md5('SIC805')::uuid, 'x')$$);
select pg_temp.vender('un PDF final que falló', $$insert into bitacora (folio_id, operacion, error)
  values (md5('SIC805')::uuid, 'pdf_final', 'x')$$);
select pg_temp.vender('un PDF final listo', $$update finales set hecho = 'x' where folio_id = md5('SIC805')::uuid$$);
select is_empty('select * from cambios_de_venta', 'ADM-1: el operador no puede leer la cuenta') from pg_temp.ser('operador');

-- La huella de otra base, o una rota, empieza de nuevo.
select matches((select cambios_sin_senal(h) ->> 'parcial'), 'false', format('ENT-7: con "%s" manda todo', h))
  from unnest(array['', 'x', '1 ' || md5('ajena')::uuid || ' abc',
    '999999999999 ' || md5('SIC801')::uuid || ' abc']) h;

-- En partes: lo que sigue se pide con la huella de la anterior, sin repetir ni saltar.
select set_config('role', 'postgres', true);
set constraints all deferred;
insert into folios (id, numero, version_vigente_id) select md5('m' || n)::uuid, 2000 + n, md5('mv' || n)::uuid from generate_series(1, 600) n;
insert into versiones (id, folio_id, numero, empresa_id, contacto_id)
  select md5('mv' || n)::uuid, md5('m' || n)::uuid, 1, v.empresa_id, v.contacto_id
  from generate_series(1, 600) n, versiones v where v.id = (select version_vigente_id from folios where folio = 'SIC801');
set constraints all immediate;
select pg_temp.ser('operador');
create temp table partes as with recursive p as (
  select 1 as n, cambios_sin_senal() as d
  union all select n + 1, cambios_sin_senal(d ->> 'huella') from p where (d ->> 'siguen')::boolean and n < 9
) select * from p;
select results_eq($$select n, jsonb_array_length(d -> 'folios'), (d ->> 'siguen')::boolean from partes order by n$$,
  $$values (1, 500, true), (2, (select count(*)::int - 500 from folios), false)$$, 'ENT-7: en partes de 500');
select is((select count(distinct f ->> 'id') from partes, jsonb_array_elements(d -> 'folios') f), (select count(*) from folios),
  'ENT-7: entre todas llega cada folio una vez');

select throws_ok($$select cambios_sin_senal()$$, '42501', 'No tienes permiso para ver entregas',
  'ADM-1: desactivado recibe un error, no una lista vacía') from pg_temp.ser('desactivado');
select throws_ok($$insert into folios_indice values (md5('x')::uuid, 0, 'x', '{}')$$, '42501', null,
  'ADM-1: nadie escribe el índice') from pg_temp.ser('vendedor');
select throws_ok($$select indexar('{}')$$, '42501', null, 'ADM-1: ni lo recalcula');

-- VEN-1: lo buscado y su estatus, después de todo lo anterior.
select is(pg_temp.estatus('SIC802'), 'Cancelado', 'VEN-1: el estatus de la lista está al día');
select is((select count(*)::int from buscar_folios('otro nombre', null, 1000) where folio in ('SIC801', 'SIC804')), 2,
  'VEN-1: encuentra por el nombre nuevo');
select is_empty($$select f.folio from folios_estado f join folios_indice i using (folio_id) where f.estatus <> i.estatus$$,
  'VEN-1: el índice coincide con lo calculado en todos');
select results_eq($$select folio from buscar_folios('sic801') limit 1$$, array['SIC801'], 'VEN-1: primero el folio exacto');

-- CIE-2: el estado del PDF final viaja con el folio.
select is(abrir_folio('SIC803') - '{final,pendientes,cancelaciones}'::text[], consultar_folio('SIC803'), 'VEN-1: abrir trae lo mismo que consultar');
select is(abrir_folio('SIC803') ->> 'final', null, 'CIE-2: sin final pedido');
select set_config('role', 'postgres', true);
insert into finales (folio_id, servidor) values (md5('SIC803')::uuid, 'x');
select pg_temp.ser('vendedor');
select is(abrir_folio('SIC803') ->> 'final', 'creando', 'CIE-2: se está creando');
select set_config('role', 'postgres', true);
insert into bitacora (folio_id, operacion, error) values (md5('SIC803')::uuid, 'pdf_final', 'x');
select pg_temp.ser('vendedor');
select is(abrir_folio('SIC803') ->> 'final', 'fallo', 'CIE-2: no se ha podido');
select throws_ok($$select abrir_folio('SIC803')$$, '42501', null, 'ADM-1: el operador no abre folios con precios')
  from pg_temp.ser('operador');

select * from finish();
