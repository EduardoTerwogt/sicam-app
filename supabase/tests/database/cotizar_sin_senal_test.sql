-- COT-9: lo que baja el celular para cotizar sin señal y lo que manda después, con los datos de seed.sql.
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.como(quien text, consulta text) returns text language plpgsql as $$
declare resultado text;
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', md5(quien)::uuid, 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
  execute consulta into resultado;
  perform set_config('role', 'postgres', true);
  return resultado;
end $$;
create function pg_temp.generar(clave text, precio numeric, mas jsonb default '{}') returns text language sql as
  $$select pg_temp.como('vendedor', format('select public.guardar_cotizacion(%L, %L)', md5(clave)::uuid,
    jsonb_build_object('empresa', '{"nombre": "GRUPO DEMO"}'::jsonb, 'contacto', '{"nombre": "X", "telefono": "1"}'::jsonb,
      'con_iva', true, 'partidas', jsonb_build_array(jsonb_build_object('nombre', 'PALA SIN SEÑAL', 'cantidad', 1,
        'unitario', precio))) || mas))$$;
create function pg_temp.en_catalogo() returns numeric language sql as $$
  select unitario from precios_producto pp join productos p on p.id = pp.producto_id
  where descripcion = 'PALA SIN SEÑAL' order by pp.creado_en desc limit 1$$;
create function pg_temp.precio_de(clave text) returns numeric language sql as $$
  select unitario from partida_precios pp join versiones v on v.id = pp.version_id where v.folio_id = md5(clave)::uuid$$;
create temp table copia (datos jsonb);

-- El catálogo que baja.
select throws_ok(format($$select pg_temp.como(%L, 'select public.catalogo_sin_senal()')$$, quien), '42501',
  'No tienes permiso para cotizar', 'ADM-1: no recibe precios: ' || quien) from unnest(array['operador', 'desactivado']) quien;
insert into copia select pg_temp.como('vendedor', 'select public.catalogo_sin_senal()')::jsonb;
select is((select jsonb_array_length(datos -> 'productos') from copia), (select count(*)::int from productos where unida_a is null),
  'COT-9: todos los productos');
select is((select jsonb_array_length(datos -> 'empresas') from copia), (select count(*)::int from empresas where unida_a is null),
  'COT-9: todas las empresas');
select is((select (p ->> 'unitario')::numeric from copia, jsonb_array_elements(datos -> 'productos') p
  where p ->> 'nombre' = 'PALA CUADRADA'), 180::numeric, 'COT-9: con su precio');
select is(pg_temp.como('vendedor', format('select public.catalogo_sin_senal(%L)', (select datos ->> 'huella' from copia))),
  null, 'COT-9: si nada cambió, no lo manda otra vez');

-- Lo que llega tarde.
select pg_temp.generar('antes', 100);
update precios_producto set creado_en = now() - interval '3 days' where unitario = 100
  and producto_id = (select id from productos where descripcion = 'PALA SIN SEÑAL');
insert into precios_producto (producto_id, unitario, creado_en)
  select id, 120, now() - interval '1 hour' from productos where descripcion = 'PALA SIN SEÑAL';
create temp table tarde as select jsonb_build_object('folio', null, 'total', 116, 'fecha', now() - interval '1 day',
  'precios_al', now() - interval '2 days') as datos;
select matches(pg_temp.generar('tarde', 100, (select datos from tarde)), '^SIC\d+$', 'COT-9: llega y recibe folio');
select is(pg_temp.precio_de('tarde'), 100::numeric, 'COT-9: respeta el precio de la cotización');
select is(pg_temp.en_catalogo(), 120::numeric, 'COT-9: y el catálogo conserva el que ya había cambiado');
select is((select creado_en from versiones where folio_id = md5('tarde')::uuid), now() - interval '1 day',
  'COT-9: con la hora en que se hizo');
select is((select count(*) from precios_producto pp join productos p on p.id = pp.producto_id
  where descripcion = 'PALA SIN SEÑAL'), 2::bigint, 'COT-9: sin sumar cambios de precio');
select is(pg_temp.generar('tarde', 100), (select folio from folios where id = md5('tarde')::uuid),
  'COT-9: es la misma aunque una vez haya llegado con señal');
select pg_temp.generar('otro precio', 90, (select datos from tarde));
select is(pg_temp.en_catalogo(), 120::numeric, 'COT-9: uno escrito antes tampoco pisa al más nuevo');
select is((select creado_en::date from precios_producto where unitario = 90 and folio_id = md5('otro precio')::uuid),
  (now() - interval '1 day')::date, 'COT-9: pero queda en el historial, con su hora');
select pg_temp.generar('sin cambio', 130, (select datos || '{"fecha": "2999-01-01"}' from tarde));
select is(pg_temp.en_catalogo(), 130::numeric, 'COT-9: uno nuevo sí actualiza el catálogo');
select is((select creado_en from versiones where folio_id = md5('sin cambio')::uuid), now(),
  'COT-9: con la hora adelantada, no queda en el futuro');

-- El teléfono que alguien corrigió mientras tanto no regresa al anterior; uno escrito a mano sí se guarda.
create function pg_temp.telefono() returns text language sql as
  $$select telefono from contactos where nombre = 'X' and empresa_id = (select id from empresas where nombre = 'GRUPO DEMO')$$;
set local session_replication_role = replica; -- La base no deja reescribir el historial.
update cambios set creado_en = now() - interval '3 days'; -- Lo de arriba ya estaba en la copia.
set local session_replication_role = origin;
update contactos set telefono = '2' where nombre = 'X';
select pg_temp.generar('copia', 130, (select datos from tarde));
select is(pg_temp.telefono(), '2', 'COT-9: el teléfono de la copia no pisa al corregido');
select pg_temp.generar('a mano', 130, (select datos || '{"contacto": {"nombre": "X", "telefono": "3"}}' from tarde));
select is(pg_temp.telefono(), '3', 'COT-2: el que escribió el vendedor sí');
select pg_temp.generar('con señal', 130);
select is(pg_temp.telefono(), '1', 'COT-2: con señal, como antes');

-- Un envío con error se ve en Administración hasta que llega.
select pg_temp.como('vendedor', format('select public.reportar_envio(%L, %L)', md5('falla')::uuid,
  '{"funcion": "guardar_cotizacion", "folio": null, "motivo": "Falta el teléfono", "equipo": "Android"}'));
select is((select count(*) from bitacora where clave = md5('falla')::uuid and resuelto_en is null), 1::bigint, 'ADM-1: se ve');
select pg_temp.generar('falla', 130);
select is((select count(*) from bitacora where clave = md5('falla')::uuid and resuelto_en is null), 0::bigint, 'ADM-1: al llegar se quita');

-- Lo unido sale una vez, con todo lo de la otra, y se encuentra con cualquiera de sus nombres.
select pg_temp.como('vendedor', format('select public.unir(%L, %L, array[%L::uuid])', 'empresas',
  (select id from empresas where nombre = 'GRUPO DEMO'), (select id from empresas where nombre = 'TALLER MODELO')));
update copia set datos = pg_temp.como('vendedor', 'select public.catalogo_sin_senal()')::jsonb;
create temp table unida as select e from copia, jsonb_array_elements(datos -> 'empresas') e
  where e ->> 'nombre' in ('GRUPO DEMO', 'TALLER MODELO');
select is((select e #>> '{otros,0,nombre}' from unida), 'TALLER MODELO', 'VEN-6: una sola, con el nombre de la otra');
select is((select (e -> 'obras', e -> 'contactos', e -> 'ultima')::text from unida), (
  select (c -> 'obras', (select jsonb_agg(k - 'obras') from jsonb_array_elements(c -> 'contactos') k), c -> 'ultima')::text
  from (select pg_temp.como('vendedor', format('select public.consultar_cliente(%L)', (select e ->> 'id' from unida)))::jsonb) x (c)),
  'VEN-6: con las mismas obras, contactos y última cotización que en el catálogo');

select * from finish();
rollback;
