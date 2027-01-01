-- VEN-5: consultar y corregir precios y costos sin cotizar.
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();
set constraints avisar_de_venta, avisar_de_cambio immediate; -- En la app se calcula al terminar de guardar.

create function pg_temp.ser(quien text) returns void language plpgsql as $$
begin
  perform set_config('role', 'postgres', true);
  perform set_config('request.jwt.claims',
    json_build_object('sub', md5(quien)::uuid, 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
end $$;
create function pg_temp.cemento() returns jsonb language sql as
  $$ select consultar_producto(md5('cemento')::uuid) $$;
create function pg_temp.editar(antes jsonb, despues jsonb) returns void language sql as
  $$ select editar_producto(md5('cemento')::uuid, antes, despues) $$;
create function pg_temp.producto(nombre text, unitario numeric) returns jsonb language sql as
  $$ select jsonb_build_object('nombre', nombre, 'unitario', unitario) $$;
create function pg_temp.corregir(clave text, anterior text, cambio jsonb default '{}') returns void language sql as $$
  select corregir_costo(md5(clave)::uuid, md5(anterior)::uuid,
    '{"unitario": 100, "proveedor": " ferretería  ficticia ", "fecha": "2026-12-01"}' || cambio)
$$;
grant execute on all functions in schema pg_temp to authenticated;

-- Solo acceso total.
create function pg_temp.sin_acceso(quien text) returns setof text language sql as $$
  select throws_ok(sql, '42501', null, 'ADM-1: ' || quien || ' no puede: ' || sql) from unnest(array[
    'select * from catalogo_productos('''')', 'select pg_temp.cemento()',
    'select pg_temp.editar(pg_temp.producto(''X'', 1), pg_temp.producto(''Y'', 1))',
    'select pg_temp.corregir(''nuevo'', ''costo1'')']) sql
$$;
grant execute on function pg_temp.sin_acceso(text) to authenticated;
select pg_temp.ser('operador');
select pg_temp.sin_acceso('operador');
select pg_temp.ser('desactivado');
select pg_temp.sin_acceso('desactivado');

select pg_temp.ser('vendedor');
select results_eq($$select nombre, unitario, folio_de_venta, cotizacion = fecha_corta(now() - interval '4 days'),
    venta = fecha_corta(now() - interval '3 days'), cambio = fecha_corta(now() - interval '10 days')
  from catalogo_productos('50kg cemnto')$$,
  $$values ('CEMENTO GRIS 50 KG', 200::numeric, 'SIC801', true, true, true)$$,
  'VEN-5: se encuentra con errores, y trae precio y últimas fechas');
select is((select array_agg(nombre) from catalogo_productos('')),
  (select array_agg(descripcion order by descripcion) from productos), 'VEN-5: sin buscar, todos por nombre');
select is_empty($$select * from catalogo_productos('-')$$, 'VEN-5: un signo suelto no trae todo');
select is_empty($$select * from catalogo_productos('cemento azul')$$, 'VEN-5: deben estar todas las palabras');

-- Un precio distinto en una cotización.
create temp table cotizada as select guardar_cotizacion(md5('clave')::uuid, '{
  "empresa": {"nombre": "GRUPO DEMO"}, "contacto": {"nombre": "ARQ. MODELO", "telefono": "1"}, "con_iva": true,
  "partidas": [{"nombre": "CEMENTO GRIS 50 KG", "cantidad": 1, "unitario": 210},
    {"nombre": "FLETE", "cantidad": 1, "unitario": 0}]}') as folio;
select results_eq($$select p ->> 'unitario', p ->> 'folio' from jsonb_array_elements(pg_temp.cemento() -> 'precios') p$$,
  $$values ('210', (select folio from cotizada)), ('200', null), ('190', null)$$,
  'VEN-5: una cotización actualiza el catálogo una vez, con su folio, y deja historial');
select is((select unitario from catalogo_productos('flete')), 350::numeric, 'VEN-5: un regalo no es el precio nuevo');
select is(pg_temp.cemento() #>> '{cotizacion,folio}', (select folio from cotizada), 'VEN-5: es su última cotización');

-- Copiar un precio viejo a otra versión no lo regresa al catálogo.
set local role postgres;
insert into versiones (id, folio_id, numero, empresa_id) values (md5('v3')::uuid, md5('SIC801')::uuid, 3, md5('ejemplo')::uuid);
insert into version_partidas (folio_id, version_id, partida_id, orden, producto_id, cantidad)
  values (md5('SIC801')::uuid, md5('v3')::uuid, md5('SIC801cemento')::uuid, 1, md5('cemento')::uuid, 12);
insert into partida_precios values (md5('v3')::uuid, md5('SIC801cemento')::uuid, 200);
select pg_temp.ser('vendedor');
select is(pg_temp.cemento() #>> '{precios,0,unitario}', '210', 'VEN-5: copiar un precio anterior no lo regresa');

-- Editar.
select throws_ok(format('select pg_temp.editar(pg_temp.producto(%L, 210), %L)', 'CEMENTO GRIS 50 KG', datos), 'P0001', mensaje,
    'VEN-5: ' || mensaje)
  from (values (pg_temp.producto(' ', 210), 'Falta el nombre'),
    (pg_temp.producto('CEMENTO', 0), 'El precio debe ser mayor que cero'),
    (pg_temp.producto('CEMENTO', -1), 'El precio debe ser mayor que cero'),
    ('{"nombre": "CEMENTO", "unitario": "NaN"}', 'El precio debe ser mayor que cero'),
    (pg_temp.producto('pala  cuadráda', 210), 'Ya existe ese producto. Usa “Unir repetido”')) x (datos, mensaje);
select throws_ok($$select pg_temp.editar(pg_temp.producto('CEMENTO GRIS 50 KG', 200), pg_temp.producto('CEMENTO', 220))$$,
  'P0001', 'Otra persona ya cambió este producto', 'VEN-5: no pisa lo que otra persona cambió');
set local role postgres;
insert into productos (descripcion) values ('CEMÉNTO GRIS 50 KG');
select pg_temp.ser('vendedor');
select lives_ok($$select pg_temp.editar(pg_temp.producto('CEMENTO GRIS 50 KG', 210), pg_temp.producto('CEMENTO GRIS 50 KG', 211))$$,
  'VEN-5: con otro casi igual, el precio sí se corrige');
select lives_ok($$select pg_temp.editar(pg_temp.producto('CEMENTO GRIS 50 KG', 211), pg_temp.producto('CEMENTO GRIS 50 KG', 210))$$,
  'VEN-5: y se regresa');
create temp table antes as select numero from cambios_de_venta;
select lives_ok($$select pg_temp.editar(pg_temp.producto('CEMENTO GRIS 50 KG', 210), pg_temp.producto(' cemento gris  50 kilos', 220))$$,
  'VEN-5: edita nombre y precio');
select lives_ok($$select pg_temp.editar(pg_temp.producto('CEMENTO GRIS 50 KG', 210), pg_temp.producto('CEMENTO GRIS 50 KILOS', 220))$$,
  'VEN-5: repetir el envío no falla');
select is(consultar_folio('SIC801') #>> '{versiones,0,partidas,0,nombre}', 'CEMENTO GRIS 50 KILOS', 'VEN-5: el nombre se ve en los folios');
select is(consultar_folio('SIC801') #>> '{versiones,0,partidas,0,unitario}', '200', 'VEN-5: el precio de los folios no cambia');
select is(pg_temp.cemento() #> '{precios,0}' ->> 'quien', 'VENDEDOR DEMO', 'VEN-5: dice quién lo cambió');
select is(jsonb_array_length(pg_temp.cemento() -> 'precios'), 6, 'VEN-5: y conserva los anteriores');
select is((select antes ->> 'descripcion' from cambios where tabla = 'productos'), 'CEMENTO GRIS 50 KG', 'VEN-5: el nombre anterior queda en el historial');
select ok((select numero from cambios_de_venta) > (select numero from antes), 'VEN-5: los demás equipos se enteran');
select lives_ok($$select pg_temp.editar(pg_temp.producto('CEMENTO GRIS 50 KILOS', 220), pg_temp.producto('CEMENTO GRIS 50 KILOS', null))$$,
  'VEN-5: se puede dejar sin precio');
select is((select unitario from buscar_productos('cemento gris') where nombre = 'CEMENTO GRIS 50 KILOS'), null, 'VEN-5: y al cotizar sale vacío');

-- Costos.
select results_eq($$select c ->> 'folio', c ->> 'unitario', c ->> 'proveedor', c ->> 'cantidad', c ->> 'precio'
    from jsonb_array_elements(pg_temp.cemento() -> 'costos') c$$,
  $$values ('SIC801', '150', 'PROVEEDOR DE PRUEBA', '12', '200')$$, 'VEN-5: trae lo que hace falta para la utilidad');
select throws_ok(format('select pg_temp.corregir(''nuevo'', ''costo1'', %L)', cambio), 'P0001', mensaje, 'VEN-5: ' || mensaje || ' ' || cambio)
  from (values ('{"unitario": 0}', 'Falta el costo'), ('{"unitario": "NaN"}', 'Falta el costo'),
    ('{"proveedor": " "}', 'Falta el proveedor'), ('{"fecha": null}', 'Falta la fecha'),
    ('{"fecha": "2999-01-01"}', 'La fecha de compra no puede ser futura')) x (cambio, mensaje);
select throws_ok($$select pg_temp.corregir('nuevo', 'nada')$$, 'P0001', 'No existe ese costo', 'VEN-5: no existe ese costo');
select lives_ok($$select pg_temp.corregir('nuevo', 'costo1')$$, 'VEN-5: corrige un costo');
select lives_ok($$select pg_temp.corregir('nuevo', 'costo1')$$, 'VEN-5: repetir el envío no lo duplica');
select throws_ok($$select pg_temp.corregir('otro', 'costo1')$$, 'P0001', 'Otra persona ya cambió este costo', 'VEN-5: no pisa el de otra persona');
select results_eq($$select c ->> 'unitario', c ->> 'proveedor', c ->> 'fecha' from jsonb_array_elements(pg_temp.cemento() -> 'costos') c$$,
  $$values ('100', 'FERRETERÍA FICTICIA', '01-dic-2026')$$, 'VEN-5: vale el corregido aunque la compra sea anterior');
select is((select p ->> 'costo' from jsonb_array_elements(consultar_folio('SIC801') #> '{versiones,0,partidas}') p
    where p ->> 'producto_id' = md5('cemento')::uuid::text), '100', 'VEN-5: cambia la utilidad del folio');
select is((select count(*)::int from costos where partida_id = md5('SIC801cemento')::uuid), 2, 'VEN-5: el anterior se conserva');

select * from finish();
rollback;
