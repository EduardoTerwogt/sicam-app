-- ADM-1: consulta cada tabla y vista como cada usuario, igual que lo haría la API.
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

-- Un precio reconocible en cada lugar donde puede haber precios de venta, y al menos un
-- renglón en cada tabla: una tabla vacía no prueba nada.
insert into precios_producto (producto_id, unitario) values (md5('pala')::uuid, 987654);
insert into partida_precios values (md5('SIC802-v1')::uuid, md5('SIC802disco')::uuid, 987654);
update version_precios set descuento_tipo = 'monto', descuento = 987654
  where version_id = md5('SIC802-v1')::uuid;
update partida_precios set unitario = 987654
  where version_id = md5('SIC801-v2')::uuid and partida_id = md5('SIC801cemento')::uuid;
insert into folios_apartados (clave, numero) values (md5('apartado')::uuid, 987654);
insert into cobros values (md5('SIC801')::uuid, '987654', null);
insert into bitacora (operacion, datos, error) values ('prueba', '{"unitario": 987654}', 'prueba');
insert into accesos (usuario, equipo) values (md5('vendedor')::uuid, 'Mac');
insert into finales (folio_id, servidor) values (md5('SIC803')::uuid, '987654');
insert into avisos (folio_id, para, tipo, detalle) values
  (md5('SIC803')::uuid, 'total', 'falta_precio', '987654'),
  (md5('SIC801')::uuid, 'total', 'cambio', '987654'),
  (md5('SIC801')::uuid, 'operador', 'cambio', 'VARILLA de 15 a 20');
insert into archivos (folio_id, tipo, ruta)
  select md5('SIC801')::uuid, tipo, case when tipo in ('cotizacion', 'final') then '987654' else tipo end
  from unnest(array['firma', 'foto', 'comprobante', 'cotizacion', 'final']) tipo;

create temp table lecturas (quien text, tabla text, renglones int, contenido text);
create function pg_temp.leer_todo(quien text) returns void language plpgsql as $$
declare t text; n int; c text;
begin
  for t in select table_name from information_schema.tables where table_schema = 'public' loop
    perform set_config('request.jwt.claims',
      json_build_object('sub', md5(quien)::uuid, 'role', 'authenticated')::text, true);
    perform set_config('role', 'authenticated', true);
    execute format('select count(*), string_agg(to_jsonb(x)::text, '' '') from public.%I x', t) into n, c;
    perform set_config('role', 'postgres', true);
    insert into lecturas values (quien, t, n, c);
  end loop;
end $$;
select pg_temp.leer_todo(quien)
  from unnest(array['vendedor', 'operador', 'desactivado', 'sin renglón en usuarios']) quien;

select is_empty($$select tabla from lecturas where quien = 'vendedor' and renglones = 0$$,
  'ADM-1: el vendedor lee todas las tablas, y ninguna está vacía en esta prueba');
select is_empty($$select tabla from lecturas where quien = 'operador' and contenido like '%987654%'$$,
  'ADM-1: ninguna tabla le devuelve precios de venta al operador');
-- Lista cerrada: abrirle otra tabla al operador pone esto en rojo hasta decidirlo.
select set_eq($$select tabla from lecturas where quien = 'operador' and renglones > 0$$,
  array['archivos', 'avisos', 'cancelaciones', 'contactos', 'costos', 'empresas', 'entrega_partidas',
    'entregas', 'folios', 'folios_estado', 'folios_indice', 'maquinaria_estatus', 'obra_contactos', 'obras', 'partidas',
    'partidas_estado', 'productos', 'proveedores', 'version_partidas', 'versiones'],
  'ADM-1: el operador lee solo lo que necesita');
select results_eq($$select tabla, renglones from lecturas
    where quien = 'operador' and tabla in ('archivos', 'avisos') order by tabla$$,
  $$values ('archivos', 3), ('avisos', 1)$$,
  'ADM-1: el operador no ve la cotización, el final ni los avisos de precio');
select is_empty($$select quien, tabla from lecturas
    where quien not in ('vendedor', 'operador') and renglones > 0$$,
  'ADM-1: desactivado o sin permiso no lee nada, aunque su sesión siga abierta');

select isnt((select banned_until from auth.users where id = md5('desactivado')::uuid), null,
  'ADM-1: desactivado no puede iniciar sesión');
update usuarios set activo = true where id = md5('desactivado')::uuid;
select is((select banned_until from auth.users where id = md5('desactivado')::uuid), null,
  'ADM-1: al reactivarlo puede volver a entrar');

select * from finish();
rollback;
