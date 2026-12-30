-- COT-3: guarda como lo haría la API, con los datos inventados de seed.sql, y no deja nada.
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.guardar(quien text, clave text, datos jsonb) returns text language plpgsql as $$
declare folio text;
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', md5(quien)::uuid, 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
  folio := public.guardar_cotizacion(md5(clave)::uuid, datos);
  perform set_config('role', 'postgres', true);
  return folio;
end $$;

create temp table casos (nombre text primary key, datos jsonb);
insert into casos values
('nueva', '{
  "empresa": {"nombre": " Empresa  inventada "}, "obra": {"nombre": "obra nueva"},
  "contacto": {"nombre": "arq. nuevo", "correo": "nuevo@example.com", "telefono": "5500000010"},
  "con_iva": true, "descuento_tipo": "porcentaje", "descuento": 10,
  "partidas": [
    {"nombre": "pala redonda", "cantidad": 2, "unitario": 210.5},
    {"nota": "Entregar temprano"},
    {"producto_id": null, "nombre": "disco de corte 14 in", "cantidad": 3, "unitario": null}
  ]}'),
('existente', jsonb_build_object(
  'empresa', jsonb_build_object('id', md5('ejemplo')::uuid),
  'contacto', jsonb_build_object('id', md5('prueba')::uuid, 'correo', '', 'telefono', '5500000099'),
  'con_iva', false,
  'partidas', jsonb_build_array(
    jsonb_build_object('producto_id', md5('cemento')::uuid, 'cantidad', 1, 'unitario', 200),
    jsonb_build_object('producto_id', md5('pala')::uuid, 'cantidad', 1, 'unitario', 190),
    jsonb_build_object('producto_id', md5('pala')::uuid, 'cantidad', 1, 'unitario', 185),
    jsonb_build_object('producto_id', md5('varilla')::uuid, 'cantidad', 1, 'unitario', 0),
    jsonb_build_object('producto_id', md5('flete')::uuid, 'unitario', 350))));
create function pg_temp.caso(caso text, cambio jsonb default '{}') returns jsonb language sql as
  $$select datos || cambio from casos where nombre = caso$$;

select is(pg_temp.guardar('vendedor', 'a', pg_temp.caso('nueva')), 'SIC806', 'COT-3: toma el siguiente folio');
select results_eq($$select e.nombre, e.iva_usual, o.nombre, c.nombre, c.correo, c.telefono, v.creado_por
    from folios f join versiones v on v.id = f.version_vigente_id join empresas e on e.id = v.empresa_id
    join obras o on o.id = v.obra_id join contactos c on c.id = v.contacto_id
    join obra_contactos oc on oc.obra_id = o.id and oc.contacto_id = c.id where f.folio = 'SIC806'$$,
  $$values ('EMPRESA INVENTADA', true, 'OBRA NUEVA', 'ARQ. NUEVO', 'nuevo@example.com', '5500000010', md5('vendedor')::uuid)$$,
  'COT-3: agrega el cliente nuevo y guarda quién lo hizo');
select results_eq($$select vp.orden, p.descripcion, vp.nota, vp.cantidad, pp.unitario
    from version_partidas vp left join productos p on p.id = vp.producto_id
    left join partida_precios pp using (version_id, partida_id)
    where vp.folio_id = md5('a')::uuid order by vp.orden$$,
  $$values (1, 'PALA REDONDA', null, 2::numeric, 210.5), (2, null, 'Entregar temprano', null, null),
    (3, 'DISCO DE CORTE 14 IN', null, 3, null)$$,
  'COT-3 COT-5: guarda en orden productos, notas y precios vacíos');
select is((select unitario from buscar_productos('pala redonda') limit 1), 210.5,
  'COT-3: el producto nuevo queda con su precio');
select results_eq($$select con_iva, descuento_tipo, descuento from version_precios
    join versiones v on v.id = version_id where v.folio_id = md5('a')::uuid$$,
  $$values (true, 'porcentaje', 10::numeric)$$, 'COT-4: guarda IVA y descuento');

select is(pg_temp.guardar('vendedor', 'a', pg_temp.caso('nueva')), 'SIC806', 'COT-3: reintentar regresa el mismo folio');
select is((select count(*) from folios), 6::bigint, 'COT-3: reintentar no crea otro');
select throws_ok($$select pg_temp.guardar('vendedor', 'a', pg_temp.caso('nueva', '{"con_iva": false}'))$$,
  'SIC01', 'Ya se había generado como SIC806, sin tus últimos cambios', 'COT-3: avisa si cambió después de guardarse');

select is(pg_temp.guardar('vendedor', 'b', pg_temp.caso('nueva')), 'SIC807', 'COT-3: otra cotización lleva otro folio');
select is((select count(*) from empresas where nombre = 'EMPRESA INVENTADA'), 1::bigint,
  'COT-3: un cliente que alguien ya agregó no se repite');

select lives_ok($$select pg_temp.guardar('vendedor', 'c', pg_temp.caso('existente'))$$, 'COT-3: cliente existente, sin obra');
select results_eq($$select correo, telefono from contactos where id = md5('prueba')::uuid$$,
  $$values ('prueba@example.com', '5500000099')$$, 'COT-2: el teléfono se corrige y un correo vacío no borra el anterior');
select results_eq($$select p.descripcion, count(*), (array_agg(unitario order by pp.creado_en desc))[1]
    from precios_producto pp join productos p on p.id = pp.producto_id
    where p.id in (md5('cemento')::uuid, md5('pala')::uuid, md5('varilla')::uuid)
    group by 1 order by 1$$,
  $$values ('CEMENTO GRIS 50 KG', 2::bigint, 200::numeric), ('PALA CUADRADA', 3, 185), ('VARILLA 3/8 12 M', 1, 150)$$,
  'COT-3: solo un precio distinto y mayor a cero actualiza el catálogo');
insert into casos select 'sin id', pg_temp.caso('existente', '{"obra": null,
  "empresa": {"nombre": "CONSTRUCTORA EJEMPLO"}, "contacto": {"nombre": "ING. PRUEBA", "telefono": "5500000099"}}');
select is(
  pg_temp.guardar('vendedor', 'h', jsonb_set(jsonb_set(pg_temp.caso('sin id'),
    '{empresa,id}', to_jsonb(md5('ejemplo')::uuid)), '{contacto,id}', to_jsonb(md5('prueba')::uuid))),
  pg_temp.guardar('vendedor', 'h', pg_temp.caso('sin id')),
  'COT-3: es la misma cotización aunque al reabrir la app falten los id del cliente');
select is((select count(*) from contactos where nombre = 'ING. PRUEBA'), 1::bigint,
  'COT-3: sin id, reconoce al contacto por su nombre');

insert into contactos (empresa_id, nombre, telefono) values
  (md5('ejemplo')::uuid, 'SR. PENA', '1'), (md5('ejemplo')::uuid, 'SR. PEÑA', '2');
select pg_temp.guardar('vendedor', 'i', pg_temp.caso('sin id', '{"contacto": {"nombre": "sr. peña", "telefono": "3"}}'));
select results_eq($$select nombre, telefono from contactos where nombre like 'SR. PE%' order by telefono$$,
  $$values ('SR. PENA', '1'), ('SR. PEÑA', '3')$$, 'COT-3: entre dos parecidos, usa el nombre idéntico');

-- El último renglón está mal: ni el cliente nuevo ni los demás renglones quedan.
select throws_ok($$select pg_temp.guardar('vendedor', 'd', pg_temp.caso('nueva', '{
    "empresa": {"nombre": "NO DEBE QUEDAR"},
    "partidas": [{"nombre": "TAMPOCO ESTO", "cantidad": 1}, {"nombre": "MAL", "cantidad": 0}]}'))$$,
  '23514', null, 'COT-3: una cantidad de cero no se acepta');
select is((select count(*) from empresas where nombre = 'NO DEBE QUEDAR')
  + (select count(*) from productos where descripcion = 'TAMPOCO ESTO')
  + (select count(*) from folios where id = md5('d')::uuid), 0::bigint, 'COT-3: si algo falla, no se guarda nada');

select throws_ok(format('select pg_temp.guardar(%L, %L, pg_temp.caso(%L, %L))', 'vendedor', 'e', 'nueva', cambio),
  'P0001', mensaje, 'COT-2: ' || mensaje)
from (values
  ('{"empresa": {"nombre": " "}}', 'Falta la empresa'),
  ('{"contacto": {"telefono": "1"}}', 'Falta el contacto'),
  ('{"contacto": {"nombre": "X", "telefono": " "}}', 'Falta el teléfono'),
  ('{"partidas": [{"nota": "SOLO NOTA"}]}', 'Falta un producto'),
  ('{"partidas": []}', 'Falta un producto'),
  ('{"partidas": [{"nombre": "X"}, {"nota": "Y", "unitario": 5}]}', 'Una nota no lleva precio')) x (cambio, mensaje);
select throws_ok(format('select pg_temp.guardar(%L, %L, pg_temp.caso(%L))', quien, 'f', 'nueva'), '42501',
  'No tienes permiso para cotizar', 'ADM-1: no cotiza: ' || quien)
from unnest(array['operador', 'desactivado']) quien;

insert into folios (id, numero, version_vigente_id) values (md5('999')::uuid, 999, md5('v999')::uuid);
insert into versiones (id, folio_id, numero, empresa_id) values (md5('v999')::uuid, md5('999')::uuid, 1, md5('demo')::uuid);
select is(pg_temp.guardar('vendedor', 'g', pg_temp.caso('nueva')), 'SIC1000', 'COT-3: de SIC999 pasa a SIC1000');

select * from finish();
rollback;
