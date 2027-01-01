-- VEN-7: consultar y corregir clientes sin cotizar.
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();
set constraints avisar_de_cambio immediate; -- En la app se calcula al terminar de guardar.

create function pg_temp.ser(quien text) returns void language plpgsql as $$
begin
  perform set_config('role', 'postgres', true);
  perform set_config('request.jwt.claims',
    json_build_object('sub', md5(quien)::uuid, 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
end $$;
create function pg_temp.ejemplo() returns jsonb language sql as
  $$ select consultar_cliente(md5('ejemplo')::uuid) $$;
create function pg_temp.contacto(nombre text, telefono text, correo text) returns jsonb language sql as
  $$ select jsonb_build_object('nombre', nombre, 'telefono', telefono, 'correo', correo) $$;
create function pg_temp.corregir(antes jsonb, datos jsonb) returns void language sql as
  $$ select editar_cliente('contactos', md5('prueba')::uuid, antes, datos) $$;
grant execute on all functions in schema pg_temp to authenticated;

-- Solo acceso total.
create function pg_temp.sin_acceso(quien text) returns setof text language sql as $$
  select throws_ok(sql, '42501', null, 'ADM-1: ' || quien || ' no puede: ' || sql) from unnest(array[
    'select * from catalogo_clientes('''')', 'select pg_temp.ejemplo()',
    'select pg_temp.corregir(pg_temp.contacto(''X'', ''1'', null), pg_temp.contacto(''Y'', ''1'', null))']) sql
$$;
grant execute on function pg_temp.sin_acceso(text) to authenticated;
select pg_temp.ser('operador');
select pg_temp.sin_acceso('operador');
select pg_temp.ser('desactivado');
select pg_temp.sin_acceso('desactivado');

select pg_temp.ser('vendedor');
select is((select array_agg(nombre) from catalogo_clientes('')),
  (select array_agg(nombre order by nombre) from empresas), 'VEN-7: sin buscar, todos por nombre');
select is((select array_agg(nombre) from catalogo_clientes(texto)), array[empresa], 'VEN-7: se encuentra por ' || texto)
  from (values ('ejenplo', 'CONSTRUCTORA EJEMPLO'), ('oficinas', 'CONSTRUCTORA EJEMPLO'),
    ('ejemplo ficticia', 'CONSTRUCTORA EJEMPLO'), ('bodega', 'GRUPO DEMO')) x (texto, empresa);
select is_empty($$select * from catalogo_clientes('-')$$, 'VEN-7: un signo suelto no trae todo');
select is_empty($$select * from catalogo_clientes('ejemplo bodega')$$, 'VEN-7: deben estar todas las palabras');
select results_eq($$select obras, contactos, folio is not null from catalogo_clientes('ejemplo')$$,
  $$values (2::bigint, 2::bigint, true)$$, 'VEN-7: cuenta obras y contactos, y trae la última cotización');
select is(pg_temp.ejemplo() #> '{contactos,0}', jsonb_build_object('id', md5('prueba')::uuid, 'nombre', 'ING. PRUEBA',
  'telefono', '5500000000', 'correo', 'prueba@example.com', 'obras', 'EDIFICIO MUESTRA, OFICINAS'),
  'VEN-7: cada contacto, con sus obras');
select is(pg_temp.ejemplo() #>> '{obras,1,nombre}', 'OFICINAS', 'VEN-7: trae las obras');

-- Editar.
select throws_ok(format('select pg_temp.corregir(pg_temp.contacto(''ING. PRUEBA'', ''5500000000'', ''prueba@example.com''), %L)', datos),
    'P0001', mensaje, 'VEN-7: ' || mensaje)
  from (values (pg_temp.contacto(' ', '1', null), 'Falta el nombre'),
    (pg_temp.contacto('ING. PRUEBA', ' ', null), 'Falta el teléfono'),
    (pg_temp.contacto('lic.  fictícia', '1', null), 'Ya existe ese contacto. Usa “Unir repetido”')) x (datos, mensaje);
select throws_ok($$select pg_temp.corregir(pg_temp.contacto('ING. PRUEBA', '1', 'prueba@example.com'), pg_temp.contacto('ING. PRUEBA', '2', null))$$,
  'P0001', 'Otra persona ya cambió estos datos', 'VEN-7: no pisa lo que otra persona cambió');
select throws_ok(format('select editar_cliente(%L, md5(%L)::uuid, %L, %L)', tabla, cual,
    jsonb_build_object('nombre', antes), jsonb_build_object('nombre', nuevo)), 'P0001', mensaje, 'VEN-7: ' || mensaje)
  from (values ('empresas', 'demo', 'GRUPO DEMO', 'taller modelo', 'Ya existe esa empresa. Usa “Unir repetida”'),
    ('obras', 'oficinas', 'OFICINAS', 'edificio  muestra', 'Ya existe esa obra. Usa “Unir repetida”'),
    ('obras', 'nada', 'OFICINAS', 'OTRA', 'Ese dato ya no está en el catálogo'),
    ('usuarios', 'vendedor', 'X', 'Y', 'No existe ese dato')) x (tabla, cual, antes, nuevo, mensaje);

set local role postgres;
insert into contactos (empresa_id, nombre) values (md5('ejemplo')::uuid, 'ÍNG. PRUEBA');
select pg_temp.ser('vendedor');
create temp table antes as select numero from cambios_de_venta;
select lives_ok($$select pg_temp.corregir(pg_temp.contacto('ING. PRUEBA', '5500000000', 'prueba@example.com'),
  pg_temp.contacto('ING. PRUEBA', ' 5511111111 ', ''))$$, 'VEN-7: corrige el teléfono y quita el correo');
select lives_ok($$select pg_temp.corregir(pg_temp.contacto('ING. PRUEBA', '5500000000', 'prueba@example.com'),
  pg_temp.contacto('ING. PRUEBA', '5511111111', ''))$$, 'VEN-7: repetir el envío no falla');
select is(pg_temp.ejemplo() #> '{contactos,0}' ->> 'telefono', '5511111111', 'VEN-7: queda el nuevo, aunque haya otro casi igual');
select is(pg_temp.ejemplo() #> '{contactos,0}' ->> 'correo', null, 'VEN-7: y sin correo');
select ok((select numero from cambios_de_venta) > (select numero from antes), 'VEN-7: los demás equipos se enteran');
select results_eq($$select antes ->> 'telefono', antes ->> 'correo' from cambios where tabla = 'contactos'$$,
  $$values ('5500000000', 'prueba@example.com')$$, 'VEN-7: lo anterior queda en el historial, una vez');

select throws_ok($$select pg_temp.corregir(pg_temp.contacto('ING. PRUEBA', '5511111111', ''), pg_temp.contacto('ING. PRUEBA', '', ''))$$,
  'P0001', 'Falta el teléfono', 'VEN-7: el teléfono no se puede quitar');
select pg_temp.corregir(pg_temp.contacto('ING. PRUEBA', '5511111111', ''), pg_temp.contacto('ING. PRUEBA', null, ''));
select is(pg_temp.ejemplo() #> '{contactos,0}' ->> 'telefono', null, 'VEN-7: deshacer regresa a uno que no tenía teléfono');
select pg_temp.corregir(pg_temp.contacto('ING. PRUEBA', null, ''), pg_temp.contacto('ING. PRUEBA', '5511111111', ''));

select lives_ok($$select editar_cliente('obras', md5('muestra')::uuid, '{"nombre": "EDIFICIO MUESTRA"}', '{"nombre": "torre  muestra"}')$$,
  'VEN-7: corrige una obra');
select lives_ok($$select editar_cliente('empresas', md5('ejemplo')::uuid, '{"nombre": "CONSTRUCTORA EJEMPLO"}', '{"nombre": "Constructora Ejémplo"}')$$,
  'VEN-7: corrige un acento de la empresa');
select is((select array[v #>> '{empresa,nombre}', v #>> '{obra,nombre}'] from jsonb_array_elements(consultar_folio('SIC801') -> 'versiones') v limit 1),
  array['CONSTRUCTORA EJÉMPLO', 'TORRE MUESTRA'], 'VEN-7: los nombres se ven en los folios');
select is((select count(*)::int from cambios where tabla in ('obras', 'empresas')), 2, 'VEN-7: los nombres anteriores quedan en el historial');

select * from finish();
rollback;
