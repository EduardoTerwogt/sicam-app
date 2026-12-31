-- CIE-1 y CIE-2: cuándo se crea el PDF final, qué lleva y cómo se completan los precios.
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.entrar(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', md5(quien)::uuid, 'role', 'authenticated',
    'iss', 'https://prueba.supabase.co/auth/v1')::text, true),
    set_config('role', 'authenticated', true)
$$;
-- Lo que hace guardar_entrega al final, sin los archivos.
create function pg_temp.entregar(cual text, de_folio uuid, piezas jsonb, cuando timestamptz default now())
returns void language sql as $$
  insert into entregas (id, folio_id, recibe, telefono, comentarios, entregada_en)
    values (md5(cual)::uuid, de_folio, cual, '55', 'NOTA ' || cual, cuando);
  insert into entrega_partidas (folio_id, entrega_id, partida_id, cantidad)
    select de_folio, md5(cual)::uuid, (p ->> 0)::uuid, (p ->> 1)::numeric from jsonb_array_elements(piezas) p;
$$;
create function pg_temp.pedidos(de_folio uuid) returns int language sql as $$
  select count(*)::int from net.http_request_queue q join finales f
    on convert_from(q.body, 'utf8')::jsonb = jsonb_build_object('clave', f.clave) where f.folio_id = de_folio
$$;
create function pg_temp.final(de_folio uuid) returns jsonb language sql as $$
  select datos_final(clave) from finales where folio_id = de_folio
$$;

-- Entrega única, a la que le falta un precio.
select pg_temp.entrar('operador');
set local role postgres;
select pg_temp.entregar('UNICA', md5('SIC802')::uuid,
  jsonb_build_array(jsonb_build_array(md5('SIC802pala')::uuid, 4), jsonb_build_array(md5('SIC802disco')::uuid, 10)));
select is_empty('select 1 from finales', 'CIE-2: con un precio faltante todavía no se crea');

select pg_temp.entrar('vendedor');
select results_eq($$select * from precios_por_completar('SIC802')$$,
  $$select md5('SIC802disco')::uuid, 'DISCO DE CORTE 14 IN', 10::numeric$$, 'CIE-1: dice a qué le falta precio');
select throws_ok(format('select completar_precios(%L, %L)', folio, precios), codigo, mensaje, 'CIE-1: ' || mensaje)
from (values
  ('SIC999', '[]', 'P0001', 'No existe el folio'),
  ('SIC802', format('[{"id": "%s"}]', md5('SIC802disco')::uuid), 'P0001', 'Falta un precio'),
  ('SIC802', format('[{"id": "%s", "unitario": 5}, {"id": "%s", "unitario": 1}]',
    md5('SIC802disco')::uuid, md5('SIC801cemento')::uuid), 'P0001', 'Un producto no es de este folio'),
  ('SIC802', format('[{"id": "%s", "unitario": 1}]', md5('SIC802pala')::uuid), 'SIC01', 'Un producto ya tiene otro precio')
) x (folio, precios, codigo, mensaje);
select is((select count(*) from precios_por_completar('SIC802'))::int, 1, 'CIE-1: si algo falla no guarda ninguno');
select completar_precios('SIC802', format('[{"id": "%s", "unitario": 12.5}]', md5('SIC802disco')::uuid)::jsonb)
  from generate_series(1, 2);
select is_empty($$select 1 from precios_por_completar('SIC802')$$, 'CIE-1: ya no falta ninguno, y repetirlo no falla');
select is((select array_agg(unitario) from precios_producto where producto_id = md5('disco')::uuid),
  array[12.5], 'CIE-1: el precio entra al catálogo una vez');
set local role postgres;
select is(pg_temp.pedidos(md5('SIC802')::uuid), 1, 'CIE-2: al completar el último precio se pide el final');
select is((select url from net.http_request_queue), 'https://prueba.supabase.co/functions/v1/cotizacion-pdf',
  'CIE-2: a este mismo servidor');

-- Por partes, y lo último pendiente se cancela.
insert into archivos (folio_id, entrega_id, tipo, ruta)
  values (md5('SIC801')::uuid, md5('entrega801')::uuid, 'firma', 'la-firma.png');
select pg_temp.entregar('VIEJA', md5('SIC801')::uuid,
  jsonb_build_array(jsonb_build_array(md5('SIC801cemento')::uuid, 7)), now() - interval '20 days');
select is(pg_temp.pedidos(md5('SIC801')::uuid), 0, 'CIE-2: con algo pendiente no se crea');
insert into cancelaciones (folio_id, partida_id) values (md5('SIC801')::uuid, md5('SIC801varilla')::uuid);
select is(pg_temp.pedidos(md5('SIC801')::uuid), 1, 'CIE-2: al cancelar lo último pendiente sí');
select matches(pg_temp.final(md5('SIC801')::uuid) ->> 'ruta', '^SIC801/final-[0-9a-f]{8}\.pdf$', 'CIE-2: dónde se guarda');
select is(pg_temp.final(md5('SIC801')::uuid) - 'fecha' - 'ruta' #- '{entrega,fecha}', '{
  "guardado": false,
  "folio": "SIC801", "empresa": "CONSTRUCTORA EJEMPLO", "obra": "EDIFICIO MUESTRA",
  "contacto": "ING. PRUEBA", "correo": "prueba@example.com", "telefono": "5500000000",
  "partidas": [
    {"descripcion": "CEMENTO GRIS 50 KG", "cantidad": 12, "unitario": 200, "importe": 2400},
    {"descripcion": "FLETE", "cantidad": null, "unitario": 350, "importe": null},
    {"descripcion": "ENTREGAR ANTES DE LAS 12", "cantidad": null, "unitario": null, "importe": null}],
  "subtotal": 2400, "otros": -240, "iva": 345.6, "total": 2505.6,
  "entrega": {"recibe": "SR. RECIBE", "telefono": "5500000009", "comentario": "FALTA CEMENTO",
    "firma": "la-firma.png"}}'::jsonb,
  'CIE-2: solo lo entregado, con sus totales y la entrega más reciente, aunque otra llegue después');

update archivos set ruta = null, drive_id = 'x' where ruta = 'la-firma.png';
select throws_ok($$select pg_temp.final(md5('SIC801')::uuid)$$, 'P0001', 'La firma ya solo está en Drive',
  'CIE-2: si no puede leer la firma lo dice, y no crea un final sin ella');

-- La misma entrega registrada dos veces, antes de completar el folio.
select pg_temp.entrar('vendedor');
select guardar_cotizacion(md5('doble')::uuid, '{"empresa": {"nombre": "PRUEBA"},
  "contacto": {"nombre": "PRUEBA", "telefono": "1"}, "con_iva": false,
  "partidas": [{"nombre": "A", "cantidad": 3, "unitario": 10}, {"nombre": "B", "cantidad": 1, "unitario": 5}]}');
select guardar_cotizacion(md5('nada')::uuid, '{"empresa": {"nombre": "PRUEBA"},
  "contacto": {"nombre": "PRUEBA", "telefono": "1"}, "con_iva": false,
  "partidas": [{"nombre": "A", "cantidad": 3, "unitario": 10}]}');
set local role postgres;
create temp table partes as select p.partida_id, p.descripcion from partidas_estado p where folio_id = md5('doble')::uuid;
select pg_temp.entregar(cual, md5('doble')::uuid, (select jsonb_build_array(jsonb_build_array(partida_id, piezas))
  from partes where descripcion = producto))
from (values ('D1', 'A', 3), ('D2', 'A', 3), ('D3', 'B', 1)) x (cual, producto, piezas);
select ok(pg_temp.final(md5('doble')::uuid) @> '{"subtotal": 35, "total": 35, "partidas": [{"cantidad": 3}, {"cantidad": 1}]}',
  'CIE-2: lo entregado dos veces no se cobra dos veces');

insert into cancelaciones (folio_id, partida_id)
  select folio_id, partida_id from partidas_estado where folio_id = md5('nada')::uuid;
select is_empty($$select 1 from finales where folio_id = md5('nada')::uuid$$,
  'VEN-2: un folio cancelado sin entregas no tiene final');

-- Si falla se repite, y queda en la bitácora.
create temp table clave as select clave from finales where folio_id = md5('SIC802')::uuid;
grant select on clave to service_role, authenticated;
select reintentar_finales();
select is_empty('select 1 from bitacora', 'CIE-2: antes de cinco minutos no se repite');
update finales set llamado_en = now() - interval '6 minutes' where folio_id = md5('SIC802')::uuid;
insert into net._http_response (id, status_code, content)
  select peticion, 500, 'motivo' from finales where folio_id = md5('SIC802')::uuid;
select reintentar_finales();
select is(pg_temp.pedidos(md5('SIC802')::uuid), 2, 'CIE-2: si falla se vuelve a pedir');
update finales set llamado_en = now() - interval '11 minutes' where folio_id = md5('SIC802')::uuid;
select reintentar_finales();
select results_eq('select folio_id, operacion, error, intentos, resuelto_en is null from bitacora',
  $$values (md5('SIC802')::uuid, 'pdf_final', 'El servidor no contestó', 2, true)$$,
  'CIE-2: un renglón por folio en la bitácora, con el último motivo');

-- Queda uno solo.
set local role service_role;
select throws_ok('select anotar_final(clave) from clave', 'P0001', null, 'CIE-2: no se anota un archivo que no se guardó');
set local role postgres;
insert into storage.objects (bucket_id, name) values ('archivos', ruta_final('SIC802'));
set local role service_role;
select anotar_final(clave) from clave, generate_series(1, 2);
select throws_ok('select datos_final(clave) from clave', 'P0002', null, 'CIE-2: la clave ya no sirve');
set local role postgres;
select is_empty('select 1 from bitacora where resuelto_en is null', 'CIE-2: al lograrlo, el error queda resuelto');
select pg_temp.entregar('REPETIDA', md5('SIC802')::uuid, jsonb_build_array(jsonb_build_array(md5('SIC802pala')::uuid, 4)));
update finales set llamado_en = now() - interval '1 day' where folio_id = md5('SIC802')::uuid;
select reintentar_finales();
select results_eq($$select (select count(*) from archivos where tipo = 'final')::int,
    pg_temp.pedidos(md5('SIC802')::uuid)$$, 'values (1, 3)',
  'CIE-2: un solo final, aunque después llegue una entrega repetida');

-- Una entrega hecha sin señal que llega después de cancelar el resto y de crear el final.
insert into storage.objects (bucket_id, name) values ('archivos', ruta_final('SIC801'));
select anotar_final(clave) from finales where folio_id = md5('SIC801')::uuid;
update archivos set ruta = null, drive_id = 'y' where folio_id = md5('SIC801')::uuid and tipo = 'final';
update finales set llamado_en = now() - interval '1 day';
select reintentar_finales();
select is(pg_temp.pedidos(md5('SIC801')::uuid), 1, 'CIE-2: ya creado no se repite, aunque pase a Drive');
select pg_temp.entregar('TARDE', md5('SIC801')::uuid, jsonb_build_array(jsonb_build_array(md5('SIC801varilla')::uuid, 3)),
  now() + interval '1 hour');
insert into archivos (folio_id, entrega_id, tipo, ruta)
  values (md5('SIC801')::uuid, md5('TARDE')::uuid, 'firma', 'firma-tarde.png');
select is(pg_temp.pedidos(md5('SIC801')::uuid), 2, 'CIE-2, ENT-7: si suma piezas se pide otra vez');
select ok(pg_temp.final(md5('SIC801')::uuid) @> '{"partidas": [{"descripcion": "VARILLA 3/8 12 M", "cantidad": 3}],
  "entrega": {"recibe": "TARDE", "firma": "firma-tarde.png"}}', 'CIE-2: con todo lo entregado y la última firma');
select throws_ok($$select anotar_final(clave) from finales where folio_id = md5('SIC801')::uuid$$, 'P0001',
  'No se guardó el archivo', 'CIE-2: uno que se estaba creando con menos piezas no cuenta');
insert into storage.objects (bucket_id, name) values ('archivos', ruta_final('SIC801'));
select anotar_final(clave) from finales where folio_id = md5('SIC801')::uuid;
select is((select count(*)::int from archivos where folio_id = md5('SIC801')::uuid and tipo = 'final'), 2,
  'CIE-2: el anterior se conserva');

-- La entrega tardía es de un producto cancelado y sin precio.
select pg_temp.entrar('vendedor');
select guardar_cotizacion(md5('sin precio')::uuid, '{"empresa": {"nombre": "PRUEBA"},
  "contacto": {"nombre": "PRUEBA", "telefono": "1"}, "con_iva": false,
  "partidas": [{"nombre": "A", "cantidad": 3, "unitario": 10}, {"nombre": "C", "cantidad": 2}]}');
set local role postgres;
create temp table otras as select p.partida_id, p.descripcion from partidas_estado p
  where folio_id = md5('sin precio')::uuid;
select pg_temp.entregar('E1', md5('sin precio')::uuid, (select jsonb_build_array(jsonb_build_array(partida_id, 3))
  from otras where descripcion = 'A'));
insert into cancelaciones (folio_id, partida_id)
  select md5('sin precio')::uuid, partida_id from otras where descripcion = 'C';
insert into storage.objects (bucket_id, name)
  select 'archivos', ruta_final(folio) from folios where id = md5('sin precio')::uuid;
select anotar_final(clave) from finales where folio_id = md5('sin precio')::uuid;
select pg_temp.entregar('E2', md5('sin precio')::uuid, (select jsonb_build_array(jsonb_build_array(partida_id, 2))
  from otras where descripcion = 'C'));
select results_eq($$select hecho, pg_temp.pedidos(folio_id) from finales where folio_id = md5('sin precio')::uuid$$,
  'values (null::text, 1)', 'CIE-2: el anterior ya no vale, y el nuevo espera el precio');
select pg_temp.entrar('vendedor');
select completar_precios(folio, (select jsonb_build_array(jsonb_build_object('id', id, 'unitario', 5))
  from precios_por_completar(folio))) from folios where id = md5('sin precio')::uuid;
set local role postgres;
select is(pg_temp.pedidos(md5('sin precio')::uuid), 2, 'CIE-1, CIE-2: con el precio se pide el nuevo');

-- Una carga directa, como la de los datos de hoy.
select set_config('request.jwt.claims', '', true);
select pg_temp.entregar('CARGA', folio_id, jsonb_agg(jsonb_build_array(partida_id, pedido)))
  from partidas_estado where folio_id = md5('SIC805')::uuid group by folio_id;
select is_empty($$select 1 from finales where folio_id = md5('SIC805')::uuid$$, 'CIE-2: cargar datos no crea finales');

select pg_temp.entrar('operador');
select throws_ok($$select precios_por_completar('SIC803')$$, '42501', null, 'CIE-1: el operador no ve qué precio falta');
select throws_ok($$select completar_precios('SIC803', '[]')$$, '42501', null, 'CIE-1: el operador no pone precios');
select throws_ok('select datos_final(clave) from clave', '42501', null, 'CIE-2: el operador no pide los datos del final');
select throws_ok('select anotar_final(clave) from clave', '42501', null, 'CIE-2: ni lo anota');
select is_empty('select 1 from finales', 'CIE-2: ni ve su clave');
select is_empty($$select 1 from archivos where tipo = 'final'$$, 'CIE-2: ni sabe dónde está');
select is_empty($$select 1 from storage.objects where name like '%/final-%'$$, 'CIE-2: ni puede abrirlo');
set local role postgres;
select pg_temp.entrar('vendedor');
select isnt_empty($$select 1 from storage.objects where name like 'SIC802/final-%'$$, 'CIE-2: el vendedor sí');

select * from finish();
rollback;
