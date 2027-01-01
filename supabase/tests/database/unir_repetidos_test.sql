-- VEN-6: unir repetidos y separarlos.
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();
set constraints avisar_de_union immediate; -- En la app se calcula al terminar de guardar.

-- Una empresa repetida, con una obra y un contacto que también se repiten.
insert into empresas (id, nombre) values (md5('ejemplo2')::uuid, 'EJEMPLO SA DE CV');
insert into obras (id, empresa_id, nombre) values (md5('oficinas2')::uuid, md5('ejemplo2')::uuid, 'OFICINA CENTRAL');
insert into contactos (id, empresa_id, nombre, telefono) values (md5('prueba2')::uuid, md5('ejemplo2')::uuid, 'INGENIERO PRUEBA', '9');
insert into obra_contactos (obra_id, contacto_id) values (md5('oficinas2')::uuid, md5('prueba2')::uuid);
insert into productos (id, descripcion) values (md5('cemento2')::uuid, 'CEMENTO EN SACO');
insert into precios_producto (producto_id, unitario) values (md5('cemento2')::uuid, 999);

create function pg_temp.ser(quien text) returns void language plpgsql as $$
begin
  perform set_config('role', 'postgres', true);
  perform set_config('request.jwt.claims',
    json_build_object('sub', md5(quien)::uuid, 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
end $$;
create function pg_temp.unir(tabla text, queda text, repetidos text) returns void language sql as
  $$ select unir(tabla, md5(queda)::uuid, array(select md5(r)::uuid from unnest(string_to_array(repetidos, ',')) r)) $$;
create function pg_temp.separar(tabla text, cual text) returns void language sql as $$ select separar(tabla, array[md5(cual)::uuid]) $$;
create function pg_temp.cotizar(clave text, datos jsonb) returns text language sql as $$
  select guardar_cotizacion(md5(clave)::uuid, '{"empresa": {"nombre": "EJEMPLO SA DE CV"}, "obra": {"nombre": "OFICINA CENTRAL"},
    "contacto": {"nombre": "INGENIERO PRUEBA", "telefono": "5"}, "con_iva": true,
    "partidas": [{"nombre": "CEMENTO EN SACO", "cantidad": 1, "unitario": 300}]}' || datos)
$$;
-- Con qué se guardó.
create function pg_temp.guardada(clave text) returns text[] language sql as $$
  select array[e.nombre, o.nombre, c.nombre, p.descripcion] from versiones v join empresas e on e.id = v.empresa_id
    join obras o on o.id = v.obra_id join contactos c on c.id = v.contacto_id
    join version_partidas r on r.version_id = v.id join productos p on p.id = r.producto_id where v.folio_id = md5(clave)::uuid
$$;
create function pg_temp.nombres(lista jsonb) returns text[] language sql as
  $$ select coalesce(array_agg(x ->> 'nombre'), '{}') from jsonb_array_elements(lista) x $$;
grant execute on all functions in schema pg_temp to authenticated;

select pg_temp.ser('vendedor');
select pg_temp.cotizar('antes', '{}');
select pg_temp.ser('operador');
select throws_ok($$select pg_temp.unir('productos', 'cemento', 'cemento2')$$, '42501', null, 'ADM-1: el operador no une');
select throws_ok($$select pg_temp.separar('productos', 'cemento2')$$, '42501', null, 'ADM-1: ni separa');

select pg_temp.ser('vendedor');
create temp table sin_unir as select consultar_producto(md5('cemento')::uuid) as cemento, consultar_producto(md5('cemento2')::uuid) as cemento2,
  consultar_cliente(md5('ejemplo')::uuid) as ejemplo, consultar_cliente(md5('ejemplo2')::uuid) as ejemplo2,
  (select numero from cambios_de_venta) as numero;

select throws_ok(format('select pg_temp.unir(%L, %L, %L)', tabla, queda, repetidos), 'P0001', mensaje, 'VEN-6: ' || mensaje)
  from (values ('productos', 'cemento', 'cemento', 'Otra persona ya cambió estos datos'),
    ('productos', 'nada', 'cemento', 'Otra persona ya cambió estos datos'), ('productos', 'cemento', '', 'Elige los repetidos'),
    ('usuarios', 'x', 'y', 'No existe ese dato'),
    ('obras', 'oficinas', 'bodega', 'Deben ser de la misma empresa')) x (tabla, queda, repetidos, mensaje);

-- Productos.
select lives_ok($$select pg_temp.unir('productos', 'cemento', 'cemento2')$$, 'VEN-6: une un producto');
select lives_ok($$select pg_temp.unir('productos', 'cemento', 'cemento2')$$, 'VEN-6: repetir el envío no falla');
select ok((select numero from cambios_de_venta) > (select numero from sin_unir), 'VEN-6: los demás equipos se enteran');
select results_eq($$select nombre, unitario, igual from buscar_productos('cemento en saco') limit 1$$,
  $$values ('CEMENTO GRIS 50 KG', 200::numeric, true)$$, 'VEN-6: al escribir el repetido sale el que quedó, con su precio');
select results_eq($$select nombre, unitario, folio_de_venta from catalogo_productos('cemento saco')$$,
  $$values ('CEMENTO GRIS 50 KG', 200::numeric, 'SIC801')$$, 'VEN-6: también en el catálogo');
select ok((select consultar_producto(md5('cemento')::uuid) -> 'precios' @> '[{"unitario": 999}, {"unitario": 300}, {"unitario": 200}]'),
  'VEN-6: suma los precios');
select is(consultar_producto(md5('cemento2')::uuid) ->> 'nombre', 'CEMENTO GRIS 50 KG', 'VEN-6: el repetido abre el que quedó');
select is(pg_temp.nombres(consultar_producto(md5('cemento')::uuid) -> 'unidos'), array['CEMENTO EN SACO'], 'VEN-6: dice cuáles están unidos');
select throws_ok($$select editar_producto(md5('cemento')::uuid, '{"nombre": "CEMENTO GRIS 50 KG", "unitario": 200}', '{"nombre": "cemento en saco", "unitario": 200}')$$,
  'P0001', 'Ese nombre es de uno de sus repetidos. Sepáralo para usarlo', 'VEN-6: no sugiere unir lo que ya está unido');

-- Clientes.
select lives_ok($$select pg_temp.unir('empresas', 'ejemplo', 'ejemplo2')$$, 'VEN-6: une una empresa');
select is(pg_temp.nombres(consultar_cliente(md5('ejemplo')::uuid) -> 'obras'), array['EDIFICIO MUESTRA', 'OFICINA CENTRAL', 'OFICINAS'],
  'VEN-6: suma sus obras');
select lives_ok($$select pg_temp.unir('obras', 'oficinas', 'oficinas2')$$, 'VEN-6: une una obra');
select lives_ok($$select pg_temp.unir('contactos', 'prueba', 'prueba2')$$, 'VEN-6: une un contacto');
select is(pg_temp.nombres(consultar_cliente(md5('ejemplo')::uuid) -> 'unidos'),
  array['EJEMPLO SA DE CV', 'OFICINA CENTRAL', 'INGENIERO PRUEBA'], 'VEN-6: dice qué está unido');
select results_eq($$select nombre, igual from buscar_empresas('ejemplo sa de cv') limit 1$$,
  $$values ('CONSTRUCTORA EJEMPLO', true)$$, 'VEN-6: al escribir la repetida sale la que quedó');
select is((select array_agg(nombre) from catalogo_clientes('oficina central')), array['CONSTRUCTORA EJEMPLO'], 'VEN-6: también en el catálogo');
select is((select count(*)::int from catalogo_clientes('')), 3, 'VEN-6: la repetida ya no sale aparte');

-- Lo nuevo, en los que quedaron; lo de antes no cambia.
select pg_temp.cotizar('por nombre', '{}');
select pg_temp.cotizar('por id', jsonb_build_object('empresa', jsonb_build_object('id', md5('ejemplo2')::uuid),
  'obra', jsonb_build_object('id', md5('oficinas2')::uuid), 'contacto', jsonb_build_object('id', md5('prueba2')::uuid, 'telefono', '5'),
  'partidas', jsonb_build_array(jsonb_build_object('producto_id', md5('cemento2')::uuid, 'cantidad', 1, 'unitario', 300))));
select is(pg_temp.guardada(clave), array['CONSTRUCTORA EJEMPLO', 'OFICINAS', 'ING. PRUEBA', 'CEMENTO GRIS 50 KG'], 'VEN-6: se guarda en el que quedó, ' || clave)
  from unnest(array['por nombre', 'por id']) clave;
select is((select unitario from catalogo_productos('cemento gris')), 300::numeric, 'VEN-6: y el precio nuevo es suyo');
select is(pg_temp.guardada('antes'), array['EJEMPLO SA DE CV', 'OFICINA CENTRAL', 'INGENIERO PRUEBA', 'CEMENTO EN SACO'],
  'VEN-6: los folios anteriores conservan sus datos');
select is((select count(*)::int from precios_producto where producto_id = md5('cemento')::uuid and unitario = 300), 1, 'VEN-6: el precio, una vez');

-- Separar.
select lives_ok($$select pg_temp.separar('productos', 'cemento2')$$, 'VEN-6: separa un producto');
select is(consultar_producto(md5('cemento2')::uuid), (select cemento2 from sin_unir), 'VEN-6: el producto recupera lo suyo');
select is(pg_temp.nombres(consultar_producto(md5('cemento')::uuid) -> 'unidos'), '{}', 'VEN-6: y el otro ya no lo tiene');
select lives_ok($$select pg_temp.separar('empresas', 'ejemplo2')$$, 'VEN-6: separa una empresa');
select is(consultar_cliente(md5('ejemplo2')::uuid) - 'contactos', (select ejemplo2 - 'contactos' from sin_unir), 'VEN-6: la empresa recupera lo suyo');
select is(pg_temp.nombres(consultar_cliente(md5('ejemplo2')::uuid) -> 'contactos'), array['INGENIERO PRUEBA'], 'VEN-6: y su contacto');
select is(consultar_cliente(md5('ejemplo')::uuid) -> 'unidos', '[]', 'VEN-6: nada queda unido entre dos empresas');
select lives_ok($$select pg_temp.separar('empresas', 'ejemplo2')$$, 'VEN-6: repetir el envío no falla');

select pg_temp.cotizar('abierta', jsonb_build_object('empresa', jsonb_build_object('id', md5('ejemplo')::uuid, 'nombre', 'CONSTRUCTORA EJEMPLO'),
  'obra', jsonb_build_object('id', md5('oficinas2')::uuid, 'nombre', 'OFICINAS'),
  'contacto', jsonb_build_object('id', md5('prueba2')::uuid, 'nombre', 'INGENIERO PRUEBA', 'telefono', '5')));
select is((pg_temp.guardada('abierta'))[2:3], array['OFICINAS', 'INGENIERO PRUEBA'],
  'VEN-6: una cotización que estaba abierta al separar se guarda');

select * from finish();
rollback;
