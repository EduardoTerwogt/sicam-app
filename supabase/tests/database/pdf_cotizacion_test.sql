-- COT-6: lo que lleva el PDF y quién puede pedirlo, con los datos inventados de seed.sql.
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.entrar(quien text) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', md5(quien)::uuid, 'role', 'authenticated')::text, true),
    set_config('role', 'authenticated', true)
$$;

select pg_temp.entrar('vendedor');
select is(datos_cotizacion('SIC801') - 'fecha', '{
  "ruta": "SIC801/cotizacion-v2.pdf", "guardado": false,
  "folio": "SIC801", "empresa": "CONSTRUCTORA EJEMPLO", "obra": "EDIFICIO MUESTRA",
  "contacto": "ING. PRUEBA", "correo": "prueba@example.com", "telefono": "5500000000",
  "partidas": [
    {"descripcion": "CEMENTO GRIS 50 KG", "cantidad": 12, "unitario": 200, "importe": 2400},
    {"descripcion": "VARILLA 3/8 12 M", "cantidad": 20, "unitario": 150, "importe": 3000},
    {"descripcion": "FLETE", "cantidad": null, "unitario": 350, "importe": null},
    {"descripcion": "ENTREGAR ANTES DE LAS 12", "cantidad": null, "unitario": null, "importe": null}],
  "subtotal": 5400, "otros": -540, "iva": 777.6, "total": 5637.6}'::jsonb,
  'COT-6: lleva la versión vigente, en orden y con el descuento en negativo, como hoy');
select ok(datos_cotizacion('SIC802') @> '{"iva": null, "otros": null, "subtotal": 720, "total": 720}',
  'COT-6: sin IVA va vacío, que es cuando sale la nota');
select ok(datos_cotizacion('SIC803') @> '{"obra": null, "subtotal": 0, "total": 0}',
  'COT-5: sin precio ni obra también se puede crear');
select throws_ok($$select datos_cotizacion('SIC999')$$, 'P0002', null, 'COT-6: un folio que no existe da error');

-- Los mismos casos de calculos_test.dart: 3 x 100.10 + 2 x 50.
create temp table totales (tipo text, valor numeric, con_iva boolean, esperado jsonb, folio text);
insert into totales (tipo, valor, con_iva, esperado) values
  (null, null, true, '{"subtotal": 400.30, "otros": null, "iva": 64.05, "total": 464.35}'),
  ('porcentaje', 10, true, '{"subtotal": 400.30, "otros": -40.03, "iva": 57.64, "total": 417.91}'),
  ('monto', 100, true, '{"subtotal": 400.30, "otros": -100, "iva": 48.05, "total": 348.35}'),
  ('monto', 100, false, '{"subtotal": 400.30, "otros": -100, "iva": null, "total": 300.30}'),
  ('monto', 900, true, '{"subtotal": 400.30, "otros": -400.30, "iva": 0, "total": 0}');
update totales set folio = guardar_cotizacion(gen_random_uuid(), jsonb_build_object(
  'empresa', '{"nombre": "PRUEBA PDF"}'::jsonb,
  'contacto', '{"nombre": "PRUEBA", "telefono": "1"}'::jsonb,
  'con_iva', con_iva, 'descuento_tipo', tipo, 'descuento', valor,
  'partidas', '[{"nombre": "A", "cantidad": 3, "unitario": 100.10},
    {"nombre": "B", "cantidad": 2, "unitario": 50}]'::jsonb));
select ok(datos_cotizacion(folio) @> esperado,
  format('COT-4: el PDF y la app dan el mismo total: %s %s, IVA %s', tipo, valor, con_iva))
from totales;

set local role postgres;
insert into versiones (id, folio_id, numero, empresa_id, creado_en) values
  (md5('noche')::uuid, md5('SIC802')::uuid, 2, md5('demo')::uuid, '2027-01-01 03:00Z');
insert into version_precios (version_id, con_iva) values (md5('noche')::uuid, false);
update folios set version_vigente_id = md5('noche')::uuid where folio = 'SIC802';
select pg_temp.entrar('vendedor');
select is(datos_cotizacion('SIC802') ->> 'fecha', '31-dic-2026', 'COT-6: la fecha es la de México, como hoy');

-- Guardar el archivo.
select throws_ok($$select anotar_cotizacion('SIC801/cotizacion-v2.pdf')$$, 'P0001', null,
  'COT-6: no se anota un archivo que no se guardó');
insert into storage.objects (bucket_id, name) values ('archivos', 'SIC801/cotizacion-v2.pdf');
select anotar_cotizacion('SIC801/cotizacion-v2.pdf'), anotar_cotizacion('SIC801/cotizacion-v2.pdf');
select is((select count(*) from archivos where tipo = 'cotizacion')::int, 1, 'COT-6: anotarlo dos veces no lo repite');
select ok(datos_cotizacion('SIC801') @> '{"guardado": true}', 'COT-6: después se entrega el guardado');
select throws_ok($$insert into storage.objects (bucket_id, name) values ('archivos', 'SIC900/cotizacion-v1.pdf')$$,
  '42501', null, 'COT-6: solo se guarda la cotización de un folio que existe');
with cambio as (update storage.objects set name = 'SIC801/cotizacion-v9.pdf' returning 1)
  select is((select count(*) from cambio)::int, 0, 'COT-6: un archivo guardado no se cambia');

set local role postgres;
create function pg_temp.sin_permiso(quien text) returns setof text language plpgsql as $f$
begin
  perform pg_temp.entrar(quien);
  return next throws_ok($$select datos_cotizacion('SIC801')$$, '42501', null, 'ADM-1: sin datos: ' || quien);
  return next throws_ok($$select anotar_cotizacion('SIC801/cotizacion-v2.pdf')$$, '42501', null,
    'ADM-1: no anota: ' || quien);
  return next is_empty('select 1 from storage.objects', 'ADM-1: no ve los archivos: ' || quien);
  return next throws_ok($$insert into storage.objects (bucket_id, name)
    values ('archivos', 'SIC801/cotizacion-v3.pdf')$$, '42501', null, 'ADM-1: no guarda: ' || quien);
end $f$;
select pg_temp.sin_permiso('operador');
set local role postgres;
select pg_temp.sin_permiso('desactivado');

select * from finish();
rollback;
