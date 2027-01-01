-- Usa los datos inventados de seed.sql y no deja nada guardado.
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.estado(clave text) returns text language sql as $$
  select concat_ws('/', coalesce(pedido::text, '-'), entregado, cancelado, coalesce(falta::text, '-'), pendiente::text)
  from public.partidas_estado where partida_id = md5(clave)::uuid
$$;
create function pg_temp.estatus(clave text) returns text language sql as $$
  select estatus from public.folios_estado where folio = clave
$$;

-- Falta = pedido - entregado - cancelado
select is(pg_temp.estado('SIC801cemento'), '12/5/0/7/true', 'ENT-2: falta lo no entregado');
select is(pg_temp.estado('SIC801varilla'), '20/0/8/12/true', 'VEN-2: lo cancelado ya no falta');
select is(pg_temp.estado('SIC801flete'), '-/0/0/-/false', 'ENT-2: sin cantidad se entrega completo');
select is(pg_temp.estado('SIC801nota'), null, 'COT-5: una nota no se entrega');
select results_eq(
  'select folio, estatus from folios_estado order by folio',
  $$values ('SIC801', 'En parte'), ('SIC802', 'Pendiente'), ('SIC803', 'Entregado'),
    ('SIC804', 'Cancelado'), ('SIC805', 'Entregado')$$,
  'VEN-1: estatus de cada folio');

-- Una versión nueva no cambia lo entregado: baja el cemento, quita el flete y pide varilla de más.
insert into versiones (id, folio_id, numero, empresa_id)
  select md5('v3')::uuid, folio_id, 3, empresa_id from versiones where id = md5('SIC801-v2')::uuid;
insert into version_partidas (folio_id, version_id, partida_id, orden, producto_id, cantidad)
  select folio_id, md5('v3')::uuid, partida_id, orden, producto_id,
    case when partida_id = md5('SIC801cemento')::uuid then 3 else 30 end
  from version_partidas where version_id = md5('SIC801-v2')::uuid
    and partida_id in (md5('SIC801cemento')::uuid, md5('SIC801varilla')::uuid);
create temp table antes as select * from entrega_partidas;
update folios set version_vigente_id = md5('v3')::uuid where folio = 'SIC801';
select set_eq('select * from entrega_partidas', 'select * from antes', 'COT-7: lo entregado queda igual');
select is(pg_temp.estado('SIC801cemento'), '3/5/0/0/false', 'COT-7: conserva 5 entregadas aunque ahora pida 3');
select is(pg_temp.estado('SIC801flete'), '0/0/0/0/false', 'COT-7: lo entregado y quitado sigue visible');
select is(pg_temp.estado('SIC801varilla'), '30/0/0/30/true', 'COT-7: la partida conserva su identidad, y lo cancelado se queda en su versión');
update folios set version_vigente_id = md5('SIC801-v1')::uuid where folio = 'SIC801';
select is(pg_temp.estado('SIC801cemento'), '10/5/0/5/true', 'COT-8: vuelve a una versión anterior');

-- Cancelar y reactivar
insert into cancelaciones (id, folio_id, partida_id, cantidad) values (md5('x')::uuid, md5('SIC801')::uuid, md5('SIC801cemento')::uuid, 5);
insert into cancelaciones (folio_id, partida_id, cantidad) values (md5('SIC801')::uuid, md5('SIC801varilla')::uuid, 20);
select is(pg_temp.estado('SIC801cemento'), '10/5/5/0/false', 'VEN-2: cancelar solo quita lo pendiente');
select is(pg_temp.estatus('SIC801'), 'Entregado', 'VEN-2: con entregas queda entregado');
update folios set version_vigente_id = md5('SIC801-v2')::uuid where folio = 'SIC801';
select is(pg_temp.estado('SIC801cemento'), '12/5/0/7/true', 'VEN-2: lo cancelado en otra versión no se resta aquí');
update folios set version_vigente_id = md5('SIC801-v1')::uuid where folio = 'SIC801';
select is(pg_temp.estado('SIC801cemento'), '10/5/5/0/false', 'COT-8: al volver a su versión sigue cancelado');
update cancelaciones set reactivada_en = now() where id = md5('x')::uuid;
select is(pg_temp.estado('SIC801cemento'), '10/5/0/5/true', 'VEN-2: reactivar lo regresa');
select throws_ok($$insert into cancelaciones (folio_id, partida_id, cantidad)
  values (md5('SIC803')::uuid, md5('SIC803disco')::uuid, 1)$$, '23514', null, 'VEN-2: no se cancela lo ya entregado');
insert into cancelaciones (folio_id, partida_id) values (md5('SIC802')::uuid, md5('SIC802pala')::uuid);
select is(pg_temp.estado('SIC802pala'), '4/0/4/0/false', 'VEN-2: cancelar sin cantidad toma lo que falta');
insert into entregas (id, folio_id, entregada_en) values (md5('tarde')::uuid, md5('SIC802')::uuid, now());
insert into entrega_partidas values (md5('SIC802')::uuid, md5('tarde')::uuid, md5('SIC802pala')::uuid, 4);
select is(pg_temp.estado('SIC802pala'), '4/4/0/0/false', 'ENT-7: lo entregado sin señal gana a la cancelación');
select is((select sum(cantidad) from cancelaciones where partida_id = md5('SIC802pala')::uuid), 0::numeric,
  'ENT-7: esas piezas dejan de contar como canceladas');
insert into entregas (id, folio_id, entregada_en) values (md5('cero')::uuid, md5('SIC804')::uuid, now());
insert into entrega_partidas values (md5('SIC804')::uuid, md5('cero')::uuid, md5('SIC804pala')::uuid, null);
select is(pg_temp.estatus('SIC804'), 'Cancelado', 'VEN-2: una entrega de cero piezas no cambia el estatus');

-- Entregado sin cantidad: ponerle 10 describe lo entregado; subir a 20 deja 10 pendientes.
create function pg_temp.version_disco(v int, producto uuid, piezas numeric) returns void language sql as $$
  insert into public.versiones (id, folio_id, numero, empresa_id)
    values (md5('d' || v)::uuid, md5('SIC805')::uuid, v, md5('demo')::uuid);
  insert into public.version_partidas (folio_id, version_id, partida_id, orden, producto_id, nota, cantidad)
    values (md5('SIC805')::uuid, md5('d' || v)::uuid, md5('nueva')::uuid, 1, producto, case when producto is null then 'NOTA' end, piezas);
  update public.folios set version_vigente_id = md5('d' || v)::uuid where folio = 'SIC805';
$$;
insert into partidas (id, folio_id) values (md5('nueva')::uuid, md5('SIC805')::uuid);
select pg_temp.version_disco(2, md5('disco')::uuid, null);
insert into entrega_partidas values (md5('SIC805')::uuid, md5('entrega805')::uuid, md5('nueva')::uuid, null);
insert into entregas (id, folio_id, entregada_en) values (md5('repetida')::uuid, md5('SIC805')::uuid, now());
insert into entrega_partidas values (md5('SIC805')::uuid, md5('repetida')::uuid, md5('nueva')::uuid, null);
select is(pg_temp.estado('nueva'), '-/0/0/-/false', 'ENT-2: sin cantidad queda completo');
select pg_temp.version_disco(3, md5('disco')::uuid, 10);
select is(pg_temp.estado('nueva'), '10/10/0/0/false', 'CIE-1: la cantidad puesta después es lo entregado');
select pg_temp.version_disco(4, md5('disco')::uuid, 20);
select is(pg_temp.estado('nueva'), '20/10/0/10/true', 'COT-7: subir la cantidad no cambia lo entregado');
update folios set version_vigente_id = md5('d2')::uuid where folio = 'SIC805';
update folios set version_vigente_id = md5('d4')::uuid where folio = 'SIC805';
select is(pg_temp.estado('nueva'), '20/10/0/10/true', 'COT-8: ir y volver entre versiones no cambia lo entregado');
insert into entregas (id, folio_id, entregada_en) values (md5('quitada')::uuid, md5('SIC801')::uuid, now());
update folios set version_vigente_id = md5('SIC801-v1')::uuid where folio = 'SIC801';
insert into entrega_partidas values (md5('SIC801')::uuid, md5('quitada')::uuid, md5('SIC801flete')::uuid, null);
select is((select cantidad from entrega_partidas where entrega_id = md5('quitada')::uuid), null,
  'ENT-7: lo entregado de una partida quitada no se pierde');
select pg_temp.version_disco(5, null, null);
select is(pg_temp.estatus('SIC805'), 'Entregado', 'COT-7: volverla nota no esconde lo entregado');

-- Folios
select throws_ok($$insert into folios (numero, version_vigente_id) values (801, gen_random_uuid())$$,
  '23505', null, 'El folio nunca se repite');
insert into folios (id, numero, version_vigente_id) values
  (md5('a')::uuid, 7, md5('a7')::uuid), (md5('b')::uuid, 999, md5('b9')::uuid), (md5('c')::uuid, 1000, md5('c1')::uuid);
select results_eq('select folio from folios where numero in (7, 999, 1000) order by numero',
  array['SIC007', 'SIC999', 'SIC1000'], 'De SIC999 pasa a SIC1000');
select throws_ok('set constraints all immediate', '23503', null, 'Un folio no existe sin su versión');

-- Clientes
select results_eq($$select c.nombre from obra_contactos oc join contactos c on c.id = oc.contacto_id
  where oc.obra_id = md5('muestra')::uuid order by 1$$,
  array['ING. PRUEBA', 'LIC. FICTICIA'], 'COT-2: una obra tiene varios contactos');
select is((select count(*) from obra_contactos where contacto_id = md5('prueba')::uuid), 2::bigint,
  'COT-2: un contacto está en varias obras');
select throws_ok($$insert into obra_contactos values (md5('bodega')::uuid, md5('prueba')::uuid)$$,
  '23514', null, 'COT-2: no mezcla contactos de otra empresa');
select throws_ok($$insert into versiones (folio_id, numero, empresa_id, contacto_id)
  values (md5('SIC804')::uuid, 2, md5('ejemplo')::uuid, md5('arq')::uuid)$$,
  '23514', null, 'COT-2: una versión tampoco los mezcla');
update empresas set unida_a = md5('ejemplo')::uuid where id = md5('demo')::uuid;
select lives_ok($$insert into obra_contactos values (md5('bodega')::uuid, md5('prueba')::uuid)$$,
  'VEN-6: al unir empresas comparten obras y contactos');
select throws_ok($$update empresas set unida_a = md5('demo')::uuid where id = md5('ejemplo')::uuid$$,
  '23514', null, 'VEN-6: dos empresas no se unen en círculo');
select throws_like($$update obras set empresa_id = md5('modelo')::uuid where id = md5('muestra')::uuid$$,
  '%ni se reescriben', 'VEN-6: una obra no cambia de empresa');
select throws_ok($$insert into empresas (nombre) values (' grupo demo ')$$, '23505', null, 'COT-3: no repite una empresa');

-- Entregas: reenviar no duplica, ni se ligan a otro folio
select throws_ok($$insert into entregas (id, folio_id, entregada_en) values (md5('entrega801')::uuid, md5('SIC801')::uuid, now())$$,
  '23505', null, 'ENT-7: la misma entrega no entra dos veces');
select throws_ok($$insert into entrega_partidas values (md5('SIC801')::uuid, md5('entrega801')::uuid, md5('SIC802pala')::uuid, 1)$$,
  '23503', null, 'Una entrega solo lleva partidas de su folio');

-- Historial
update partida_precios set unitario = 210
  where version_id = md5('SIC801-v2')::uuid and partida_id = md5('SIC801cemento')::uuid;
select is((select antes ->> 'unitario' from cambios where tabla = 'partida_precios'), '200',
  'Un cambio guarda el dato anterior');
select throws_like($$delete from folios$$, '%nunca se borran%', 'Los datos no se borran');
select throws_like($$update version_partidas set cantidad = 1$$, '%ni se reescriben', 'COT-7: una versión guardada no se cambia');
select throws_like($$update costos set unitario_sin_iva = 1$$, '%ni se reescriben', 'CIE-3: un costo se agrega, no se cambia');
select is_empty($$select tablename from pg_tables t where schemaname = 'public' and not exists (
  select from pg_trigger where tgrelid = format('public.%I', tablename)::regclass and tgname = 'sin_borrar')$$,
  'Ninguna tabla se puede borrar');
select is_empty($$select tablename from pg_tables t where schemaname = 'public' and tablename not in ('bitacora', 'finales', 'folios_indice', 'cambios_de_venta', 'accesos') and not exists (
  select from pg_trigger where tgrelid = format('public.%I', tablename)::regclass
    and tgname in ('guardar_cambio', 'sin_cambiar'))$$,
  'Todas guardan su historial o no se pueden cambiar');

-- La API solo lee, y con sesión; los precios viven solo en sus tablas. Quién lee qué: permisos_test.sql.
select is_empty($$select tablename from pg_tables where schemaname = 'public' and not rowsecurity$$,
  'Todas las tablas tienen seguridad por renglón');
select is_empty($$select table_name, grantee from information_schema.role_table_grants
  where table_schema = 'public'
    and (grantee = 'anon' or (grantee = 'authenticated' and privilege_type <> 'SELECT'))$$,
  'Sin sesión no se lee nada, y con sesión nadie escribe directo');
select is_empty($$select table_name from information_schema.role_table_grants
  where table_schema = 'public' and grantee = 'service_role' and privilege_type in ('DELETE', 'TRUNCATE')$$,
  'El servidor no puede borrar ni vaciar tablas');
create function public.nueva() returns int language sql as 'select 1';
select ok(not has_function_privilege('anon', 'public.nueva()', 'execute')
  and not has_function_privilege('authenticated', 'public.nueva()', 'execute'),
  'Una función nueva nace sin acceso desde la API');
select is_empty($$select table_name, column_name from information_schema.columns where table_schema = 'public'
  and column_name ~ 'unitario|precio|descuento|importe|total'
  and table_name not in ('precios_producto', 'version_precios', 'partida_precios', 'costos',
    'version_totales')$$,
  'Los precios están en tablas aparte');

select * from finish();
rollback;
