-- VEN-1: encontrar un folio y ver todo lo suyo, con los datos inventados de seed.sql.
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.entrar(quien text) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', md5(quien)::uuid, 'role', 'authenticated')::text, true),
    set_config('role', 'authenticated', true)
$$;

-- Fechas fijas para poder buscarlas. SIC805 es del 31 de diciembre en México, aunque ya sea enero en UTC.
alter table versiones disable trigger user;
update versiones set creado_en = case folio_id
  when md5('SIC802')::uuid then '2026-03-05 18:00Z'::timestamptz
  when md5('SIC805')::uuid then '2027-01-01 03:00Z'
  else '2026-07-20 18:00Z' end;
alter table versiones enable trigger user;
select indexar(array(select id from folios)); -- En la app, la fecha de una versión nunca cambia.
insert into archivos (folio_id, entrega_id, tipo, ruta)
  select md5('SIC801')::uuid, md5('entrega801')::uuid, tipo, tipo from unnest(array['firma', 'foto', 'comprobante']) tipo;

select pg_temp.entrar('vendedor');
create function pg_temp.folios(texto text, solo text[] default null) returns text language sql as $$
  select string_agg(right(folio, 3), ' ' order by lugar)
  from buscar_folios(texto, solo) with ordinality x (folio, fecha, empresa, obra, estatus, falta, total, lugar)
$$;
select is(pg_temp.folios(texto), esperado, format('VEN-1: busca "%s"', texto))
from (values
  ('', '805 804 803 802 801'), ('SIC803', '803'), ('803', '803'), ('sic 803', '803'),
  ('constructora', '804 801'), ('ejemplo construtora', '804 801'), ('muestra', '801'),
  ('ejemplo oficinas', '804'), ('bodega 1', '805 802'),
  ('5 mar', '802'), ('05/03/2026', '802'), ('5/3/2026', '802'), ('marzo 2026', '802'), ('05-mar-2026', '802'),
  ('31 dic', '805'), ('nada de esto', null),
  -- Por producto, también con la empresa. Con errores, como siempre.
  ('pala', '804 802'), ('grupo demo pala', '802'), ('disco corte', '803 802'), ('semento', '801'),
  ('constructora disco', null), ('?', null)) x (texto, esperado);
select is(pg_temp.folios('', solo), esperado, format('VEN-1: solo %s', solo))
from (values (array['Pendiente', 'En parte'], '802 801'), (array['Entregado'], '805 803'),
  (array['Cancelado'], '804')) x (solo, esperado);
select results_eq($$select * from buscar_folios('') where folio in ('SIC801', 'SIC802', 'SIC803')$$,
  $$values ('SIC803', '20-jul-2026', 'TALLER MODELO', null, 'Entregado', true, 0.00),
    ('SIC802', '05-mar-2026', 'GRUPO DEMO', 'BODEGA 1', 'Pendiente', false, 720.00),
    ('SIC801', '20-jul-2026', 'CONSTRUCTORA EJEMPLO', 'EDIFICIO MUESTRA', 'En parte', false, 4384.80)$$,
  'VEN-1: cada folio con su fecha, estatus y total; "Falta precio" solo si ya hubo entrega');

select is((consultar_folio('SIC801') #- '{entregas,0,fecha}' #- '{entregas,0,hora}') - 'versiones' - 'archivos',
  jsonb_build_object('folio', 'SIC801', 'estatus', 'En parte', 'productos', '[
    {"nombre": "CEMENTO GRIS 50 KG", "pedido": 12, "entregado": 5, "cancelado": 0, "estatus": "En parte", "falta_precio": false},
    {"nombre": "VARILLA 3/8 12 M", "pedido": 20, "entregado": 0, "cancelado": 8, "estatus": "Pendiente", "falta_precio": false},
    {"nombre": "FLETE", "pedido": null, "entregado": 0, "cancelado": 0, "estatus": "Entregado", "falta_precio": false}]'::jsonb,
  'entregas', jsonb_build_array(jsonb_build_object('id', md5('entrega801')::uuid, 'recibe', 'SR. RECIBE',
    'telefono', '5500000009', 'comentarios', 'FALTA CEMENTO', 'productos', '[
      {"nombre": "CEMENTO GRIS 50 KG", "cantidad": 5}, {"nombre": "FLETE", "cantidad": null}]'::jsonb))),
  'VEN-1: estatus, productos y entregas');
select is(jsonb_path_query_array(consultar_folio('SIC801'), '$.versiones[*].numero'), '[2, 1]',
  'VEN-1: las versiones, primero la última');
select ok(consultar_folio('SIC801') #> '{versiones,0}' @> '{"vigente": true, "con_iva": true,
  "empresa": {"nombre": "CONSTRUCTORA EJEMPLO"}, "obra": {"nombre": "EDIFICIO MUESTRA"},
  "descuento_tipo": "porcentaje", "descuento": 10, "partidas": [
    {"nombre": "CEMENTO GRIS 50 KG", "cantidad": 12, "unitario": 200, "costo": 150},
    {"nota": "ENTREGAR ANTES DE LAS 12"}]}', 'VEN-1: cada versión con lo que se cotizó');
select is(jsonb_path_query_array(consultar_folio('SIC801'), '$.archivos[*].tipo'), '["comprobante"]',
  'VEN-1: la firma y las fotos van en el comprobante, no aparte');
select is_empty($$select folio from buscar_folios('') where consultar_folio(folio) #>> '{versiones,0,clave}' is null$$,
  'VEN-1: se abre cualquier folio, aun sin obra, precios o entregas');
select throws_ok($$select consultar_folio('SIC999')$$, 'P0002', null, 'VEN-1: un folio que no existe da error');

set local role postgres;
insert into folios (id, numero, version_vigente_id) values (md5('900')::uuid, 900, md5('v900')::uuid);
insert into versiones (id, folio_id, numero, empresa_id) values (md5('v900')::uuid, md5('900')::uuid, 1, md5('demo')::uuid);
insert into version_precios (version_id, con_iva) values (md5('v900')::uuid, true);
select pg_temp.entrar('vendedor');
select ok(consultar_folio('SIC900') @> '{"productos": [], "versiones": [{"partidas": []}]}',
  'VEN-1: un folio sin productos también se abre');

set local role postgres;
create function pg_temp.sin_permiso(quien text) returns setof text language plpgsql as $f$
begin
  perform pg_temp.entrar(quien);
  return next throws_ok($$select * from buscar_folios('')$$, '42501', null, 'ADM-1: no busca folios: ' || quien);
  return next throws_ok($$select consultar_folio('SIC801')$$, '42501', null, 'ADM-1: no abre folios: ' || quien);
  perform set_config('role', 'postgres', true);
end $f$;
select pg_temp.sin_permiso(quien) from unnest(array['operador', 'desactivado']) quien;

-- Una versión nueva quita el cemento, ya entregado en parte, y la varilla, sin entregar.
insert into versiones (id, folio_id, numero, empresa_id, contacto_id)
  select md5('v801-3')::uuid, folio_id, 3, empresa_id, contacto_id from versiones
  where id = (select version_vigente_id from folios where folio = 'SIC801');
insert into version_precios (version_id, con_iva) values (md5('v801-3')::uuid, true);
insert into version_partidas (folio_id, version_id, partida_id, orden, producto_id)
  select r.folio_id, md5('v801-3')::uuid, r.partida_id, 1, r.producto_id
  from version_partidas r join folios f on f.version_vigente_id = r.version_id join productos p on p.id = r.producto_id
  where f.folio = 'SIC801' and p.descripcion = 'FLETE';
update folios set version_vigente_id = md5('v801-3')::uuid where folio = 'SIC801';
select pg_temp.entrar('vendedor');
select is(pg_temp.folios('cemento'), '801', 'VEN-1: lo entregado se encuentra aunque ya no esté en la versión en uso');
select is(pg_temp.folios('varilla'), null, 'VEN-1: lo que se quitó sin entregar, no');

select * from finish();
rollback;
