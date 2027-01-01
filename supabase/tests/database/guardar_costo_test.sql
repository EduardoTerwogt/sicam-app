-- CIE-3: registrar el costo y el proveedor de un producto entregado.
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
create function pg_temp.datos() returns jsonb language sql as $$
  select jsonb_build_object('folio', 'SIC805', 'partida', md5('SIC805revolvedora')::uuid,
    'fecha', '2026-12-30T18:00:00Z', 'proveedor', ' ferretería  ficticia ', 'unitario', 1000.5)
$$;
create function pg_temp.con_costo(producto text) returns boolean language sql as $$
  select (p ->> 'con_costo')::boolean
  from jsonb_array_elements(datos_sin_senal() -> 'folios') f, jsonb_array_elements(f -> 'partidas') p
  where p ->> 'id' = md5(producto)::uuid::text
$$;
grant execute on all functions in schema pg_temp to authenticated;

select pg_temp.ser('operador');
select is(pg_temp.con_costo('SIC805revolvedora'), false, 'CIE-3: el celular sabe a qué le falta costo');
select is(pg_temp.con_costo('SIC801cemento'), true, 'CIE-3: y a qué no');

select throws_ok(format('select guardar_costo(md5(''nuevo'')::uuid, pg_temp.datos() || %L)', cambio), 'P0001',
    mensaje, 'CIE-3: ' || mensaje || ' ' || cambio)
  from (values ('{"proveedor": " "}', 'Falta el proveedor'), ('{"fecha": null}', 'Falta la fecha'),
    ('{"unitario": null}', 'Falta el costo'), ('{"unitario": 0}', 'Falta el costo'),
    ('{"unitario": -1}', 'Falta el costo'), ('{"unitario": "NaN"}', 'Falta el costo'),
    ('{"folio": "SIC999"}', 'El producto no es de este folio'),
    ('{"folio": "SIC801"}', 'El producto no es de este folio'),
    (jsonb_build_object('folio', 'SIC801', 'partida', md5('SIC801nota')::uuid)::text,
      'El producto no es de este folio')) x (cambio, mensaje);

select lives_ok($$select guardar_costo(md5('nuevo')::uuid, pg_temp.datos())$$, 'CIE-3: el operador registra un costo');
select lives_ok($$select guardar_costo(md5('nuevo')::uuid, pg_temp.datos())$$, 'ENT-7: repetir el envío no falla');
select results_eq($$select unitario_sin_iva, iva, unitario_con_iva, proveedor_id, registrado_en, creado_por
    from costos where partida_id = md5('SIC805revolvedora')::uuid$$,
  $$values (1000.5, 160.08, 1160.58, md5('proveedor2')::uuid, '2026-12-30T18:00:00Z'::timestamptz,
    md5('operador')::uuid)$$,
  'CIE-3: se guarda una vez, con IVA, con el proveedor que ya existía y a nombre de quien lo hizo');
select is(pg_temp.con_costo('SIC805revolvedora'), true, 'CIE-3: ya no le falta');

select pg_temp.ser('vendedor');
select lives_ok($$select guardar_costo(md5('corregido')::uuid, pg_temp.datos()
    || '{"fecha": "2026-12-30T19:00:00Z", "proveedor": "casa nueva", "unitario": 900}')$$,
  'CIE-3: el vendedor lo corrige');
select is((select count(*)::int from costos where partida_id = md5('SIC805revolvedora')::uuid), 2,
  'CIE-3: el anterior se conserva');
select results_eq($$select nombre from proveedores where nombre like 'CASA%'$$, array['CASA NUEVA'],
  'CIE-3: un proveedor nuevo se agrega solo');
select is(consultar_folio('SIC805') #> '{versiones,0,partidas,1,costo}', '900', 'CIE-3: vale el más reciente');

-- CIE-3: deshacer. Cada cosa que se deshace es un cambio más.
create function pg_temp.deshacer(clave text, vigente text, cambio jsonb) returns void language sql as $$
  select guardar_costo(md5(clave)::uuid, pg_temp.datos() || jsonb_build_object('vigente', md5(vigente)::uuid) || cambio)
$$;
select lives_ok($$select pg_temp.deshacer('d1', 'corregido', '{}')$$, 'CIE-3: deshace la corrección, aunque el reloj esté atrasado');
select is(consultar_folio('SIC805') #> '{versiones,0,partidas,1,costo}', '1000.5', 'CIE-3: vuelve el costo anterior');
select throws_ok($$select pg_temp.deshacer('d2', 'corregido', '{}')$$, 'SIC02',
  'SIC805: el costo cambió después. No se deshizo.', 'CIE-3: no pisa un cambio posterior');
select lives_ok($$select pg_temp.deshacer('d3', 'd1', '{"unitario": null, "proveedor": null}')$$, 'CIE-3: deshace el primero');
select lives_ok($$select pg_temp.deshacer('d3', 'd1', '{"unitario": null, "proveedor": null}')$$, 'ENT-7: repetirlo no falla');
select is(pg_temp.con_costo('SIC805revolvedora'), false, 'CIE-3: otra vez le falta costo');
select is((select (p ->> 'con_costo')::boolean from jsonb_array_elements(cambios_sin_senal() -> 'folios') f,
    jsonb_array_elements(f -> 'partidas') p where p ->> 'id' = md5('SIC805revolvedora')::uuid::text), false,
  'CIE-3: y así lo recibe cada equipo');
select is(consultar_folio('SIC805') #> '{versiones,0,partidas,1,costo}', 'null', 'CIE-4: la utilidad dice que falta');
select lives_ok($$select pg_temp.deshacer('d4', 'd3', '{}')$$, 'CIE-3: y lo rehace');
select is(pg_temp.con_costo('SIC805revolvedora'), true, 'CIE-3: ya no le falta');
select is((select count(*)::int from costos where partida_id = md5('SIC805revolvedora')::uuid), 5,
  'CIE-3: todo el historial se conserva');
-- Alguien más lo registró antes, sin señal, y llega después de que se deshizo.
select lives_ok($$select pg_temp.deshacer('d5', 'd4', '{"unitario": null, "proveedor": null}')$$, 'CIE-3: se deshace otra vez');
select lives_ok($$select guardar_costo(md5('tarde')::uuid, pg_temp.datos() || '{"unitario": 70}')$$, 'ENT-7: llega tarde');
select is(consultar_folio('SIC805') #> '{versiones,0,partidas,1,costo}', '70', 'ENT-7: y cuenta');

select pg_temp.ser('desactivado');
select throws_ok($$select guardar_costo(md5('otro')::uuid, pg_temp.datos())$$, '42501',
  'No tienes permiso para registrar costos', 'ADM-1: desactivado no registra costos');

select * from finish();
rollback;
