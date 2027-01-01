-- COT-7 y COT-8: modificar un folio y volver a una versión anterior, con los datos inventados de seed.sql.
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.entrar(quien text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', md5(quien)::uuid, 'role', 'authenticated',
    'iss', 'https://prueba.supabase.co/auth/v1')::text, true),
    set_config('role', 'authenticated', true)
$$;
create function pg_temp.estado(partida text) returns text language sql as $$
  select concat_ws('/', coalesce(pedido::text, '-'), entregado, cancelado, coalesce(falta::text, '-'), pendiente::text)
  from partidas_estado where partida_id = md5(partida)::uuid
$$;
-- Como lo arma la app: el total de cada partida es lo entregado más lo que falta. "cambio" va sobre una partida.
create function pg_temp.datos(folio text, partida text default null, cambio jsonb default '{}') returns jsonb language sql as $$
  select (d - 'marca' - 'version' - 'folio') || jsonb_build_object('partidas', (
    select jsonb_agg(p || jsonb_build_object('cantidad', (p ->> 'cantidad')::numeric + coalesce((p ->> 'entregado')::numeric, 0))
      || case when p ->> 'partida' = md5(partida)::uuid::text then cambio else '{}' end)
    from jsonb_array_elements(d -> 'partidas') p where cambio <> 'null' or p ->> 'partida' <> md5(partida)::uuid::text))
  from folio_por_modificar(folio) d
$$;
create function pg_temp.guardar(folio text, clave text, datos jsonb) returns integer language sql as $$
  select guardar_version(folio, md5(clave)::uuid, folio_por_modificar(folio) ->> 'marca', datos)
$$;
grant execute on all functions in schema pg_temp to authenticated;
-- Lo del operador ya no es de una versión anterior: se compara después.
create function pg_temp.del_operador(folio text) returns jsonb language sql as $$
  select f from jsonb_array_elements(folios_sin_senal(array(select id from folios x where x.folio = del_operador.folio))) f
$$;
grant execute on function pg_temp.del_operador(text) to authenticated;

select pg_temp.entrar('operador');
select throws_ok($$select folio_por_modificar('SIC801')$$, '42501', null, 'COT-7: el operador no puede modificar');
select throws_ok($$select guardar_version('SIC801', md5('v')::uuid, '', '{}')$$, '42501', null, 'COT-7: ni guardar');
select throws_ok($$select usar_version('SIC801', md5('SIC801-v1')::uuid, md5('SIC801-v2')::uuid)$$, '42501', null, 'COT-8: ni cambiar de versión');

-- Con 12 cementos (5 entregados), 20 varillas (8 canceladas) y un flete entregado sin cantidad.
select pg_temp.entrar('vendedor');
select results_eq($$select p ->> 'nombre', p ->> 'nota', p ->> 'cantidad', p ->> 'entregado', p ->> 'con_entrega', p ->> 'unitario'
    from jsonb_array_elements(folio_por_modificar('SIC801') -> 'partidas') p$$,
  $$values ('CEMENTO GRIS 50 KG', null, '7', '5', 'true', '200'), ('VARILLA 3/8 12 M', null, '12', null, 'false', '150'),
    ('FLETE', null, null, null, 'true', '350'), (null, 'ENTREGAR ANTES DE LAS 12', null, null, 'false', null)$$,
  'COT-7: abre lleno, con lo entregado aparte y sin lo cancelado');
select is(folio_por_modificar('SIC801') ->> 'version', '3', 'COT-7: dice qué versión sigue');
select throws_ok($$select folio_por_modificar('SIC804')$$, 'P0001', 'El folio está cancelado. Reactívalo primero.',
  'COT-7: uno cancelado se reactiva primero');
select throws_ok($$select folio_por_modificar('SIC999')$$, 'P0001', 'No existe el folio', 'COT-7: no inventa un folio');

-- Lo entregado no cambia.
select throws_ok(format('select pg_temp.guardar(''SIC801'', ''mal'', pg_temp.datos(''SIC801'', %L, %L))', partida, cambio),
  'P0001', 'Ya se entregó y no puede cambiar: ' || nombre, 'COT-7: rechaza ' || caso)
from (values
  ('SIC801cemento', '{"cantidad": 4}', 'CEMENTO GRIS 50 KG', 'menos piezas que las entregadas'),
  ('SIC801cemento', '{"cantidad": null}', 'CEMENTO GRIS 50 KG', 'quitar la cantidad de lo entregado'),
  ('SIC801cemento', '{"unitario": 210}', 'CEMENTO GRIS 50 KG', 'otro precio'),
  ('SIC801cemento', '{"unitario": null}', 'CEMENTO GRIS 50 KG', 'quitar el precio'),
  ('SIC801cemento', 'null', 'CEMENTO GRIS 50 KG', 'quitar lo entregado'),
  ('SIC801flete', '{"cantidad": 2}', 'FLETE', 'ponerle cantidad a lo entregado completo'),
  ('SIC801flete', 'null', 'FLETE', 'quitar lo entregado sin cantidad')) x (partida, cambio, nombre, caso);
select throws_ok($$select pg_temp.guardar('SIC801', 'mal', pg_temp.datos('SIC801') || jsonb_build_object('empresa',
    jsonb_build_object('nombre', 'OTRA'), 'obra', null, 'contacto', '{"nombre": "OTRO", "telefono": "55"}'::jsonb))$$,
  'P0001', 'Con entregas, la empresa no cambia', 'COT-7: con entregas la empresa no cambia');
select throws_ok($$select pg_temp.guardar('SIC801', 'mal', pg_temp.datos('SIC801', 'SIC801cemento', jsonb_build_object('partida', md5('SIC802pala')::uuid)))$$,
  'P0001', 'Un producto no es de este folio', 'COT-7: no usa partidas de otro folio');
select is((select count(*)::int from versiones where folio_id = md5('SIC801')::uuid), 2, 'COT-7: si algo falla no guarda nada');

-- 3 cementos menos, la varilla más barata, sin descuento y un producto nuevo.
create temp table marca as select folio_por_modificar('SIC801') ->> 'marca' as valor,
  jsonb_insert(pg_temp.datos('SIC801', 'SIC801cemento', '{"cantidad": 9}') || '{"descuento_tipo": null, "descuento": null}',
    '{partidas,-1}', '{"nombre": "PALA CUADRADA", "cantidad": 2, "unitario": 180}', true) as datos;
select is(guardar_version('SIC801', md5('v3')::uuid, valor, datos), 3, 'COT-7: guarda la versión que sigue')
  from marca, generate_series(1, 2); -- La segunda es un reintento.
select is((select count(*)::int from versiones where folio_id = md5('SIC801')::uuid), 3, 'COT-7: reintentar no la repite');
select throws_like($$select guardar_version('SIC801', md5('v3')::uuid, valor, datos || '{"con_iva": false}') from marca$$,
  'Ya se había guardado como versión 3%', 'COT-7: avisa si ya se había guardado con otros datos');
select throws_like($$select guardar_version('SIC801', md5('otra')::uuid, valor, datos) from marca$$,
  'El folio cambió mientras%', 'COT-7: no pisa lo que guardó otra persona');
select is(pg_temp.estado('SIC801cemento'), '9/5/0/4/true', 'COT-7: falta lo nuevo menos lo entregado');
select is(pg_temp.estado('SIC801varilla'), '12/0/0/12/true', 'COT-7: lo cancelado no se resta dos veces');
select is((select total from version_totales where version_id = md5('v3')::uuid), round((9 * 200 + 12 * 150 + 360) * 1.16, 2),
  'COT-7: el total es el de la versión nueva');
select is((select unitario from precios_producto where producto_id = md5('cemento')::uuid order by creado_en desc limit 1), 200::numeric,
  'COT-7: el precio que ya tenía no es un cambio de precio');

select pg_temp.entrar('operador');
select is((select string_agg(concat_ws(' ', p ->> 'descripcion', p ->> 'falta'), ', ') from jsonb_array_elements(pg_temp.del_operador('SIC801') -> 'partidas') p),
  'CEMENTO GRIS 50 KG 4, VARILLA 3/8 12 M 12, FLETE, PALA CUADRADA 2', 'COT-7, ENT-1: el operador ve solo la versión en uso');
select doesnt_match(pg_temp.del_operador('SIC801')::text, 'unitario|precio|total|descuento', 'COT-7: y sin precios');

-- Usar una anterior.
select pg_temp.entrar('vendedor');
select throws_ok($$select usar_version('SIC801', md5('SIC801-v1')::uuid, md5('v3')::uuid)$$, 'P0001',
  'La versión 1 cambia algo ya entregado: FLETE', 'COT-8: se bloquea y dice por qué');
select throws_ok($$select usar_version('SIC801', md5('SIC802-v1')::uuid, md5('v3')::uuid)$$, 'P0001',
  'Esa versión no es de este folio', 'COT-8: solo las del folio');
select usar_version('SIC801', md5('SIC801-v2')::uuid, md5('v3')::uuid) from generate_series(1, 2);
select is(pg_temp.estado('SIC801cemento') || ' ' || pg_temp.estado('SIC801varilla'), '12/5/0/7/true 20/0/8/12/true',
  'COT-8: vuelve con su cantidad y lo que tenía cancelado');
select throws_like($$select usar_version('SIC801', md5('v3')::uuid, md5('SIC801-v1')::uuid)$$, '%ya era otra%',
  'COT-8: no pisa lo que cambió otra persona');

-- Se entrega mientras se modifica: 10 cementos entregados, y la versión nueva pedía 9.
create temp table abierto as select folio_por_modificar('SIC801') ->> 'marca' as valor,
  pg_temp.datos('SIC801', 'SIC801cemento', '{"cantidad": 9}') as datos, pg_temp.datos('SIC801', 'SIC801varilla', '{"cantidad": 15}') as otros;
reset role;
insert into entregas (id, folio_id, entregada_en) values (md5('durante')::uuid, md5('SIC801')::uuid, now());
insert into entrega_partidas values (md5('SIC801')::uuid, md5('durante')::uuid, md5('SIC801cemento')::uuid, 5);
select pg_temp.entrar('vendedor');
select throws_ok($$select guardar_version('SIC801', md5('v4')::uuid, valor, datos) from abierto$$, 'P0001',
  'Ya se entregó y no puede cambiar: CEMENTO GRIS 50 KG', 'COT-7: rechaza si se entregó mientras se modificaba');
select is(guardar_version('SIC801', md5('v4')::uuid, valor, otros), 4, 'COT-7: lo que no choca con esa entrega sí se guarda') from abierto;
select is(pg_temp.estado('SIC801cemento'), '12/10/0/2/true', 'COT-7: y la entrega se respeta');
select throws_ok($$select usar_version('SIC801', md5('v3')::uuid, md5('v4')::uuid)$$, 'P0001',
  'La versión 3 cambia algo ya entregado: CEMENTO GRIS 50 KG', 'COT-8: tampoco vuelve a una con menos piezas');

-- Un producto entregado sin precio lo puede recibir, y con eso se pide el final.
select is(pg_temp.guardar('SIC803', 'v803', pg_temp.datos('SIC803', 'SIC803disco', '{"unitario": 90}')), 2, 'COT-7: pone el precio que faltaba');
select isnt_empty($$select from finales where folio_id = md5('SIC803')::uuid$$, 'COT-7, CIE-2: y se pide el PDF final');
-- El final ya creado deja de valer con otra versión, y vuelve a valer al regresar.
select pg_temp.guardar('SIC805', 'v805', pg_temp.datos('SIC805') || '{"con_iva": true}');
reset role;
insert into storage.objects (bucket_id, name) values ('archivos', ruta_final('SIC805'));
select anotar_final((select clave from finales where folio_id = md5('SIC805')::uuid));
select pg_temp.entrar('vendedor');
select is((select jsonb_array_length(jsonb_path_query_array(consultar_folio('SIC805'), '$.archivos[*] ? (@.tipo == "final")'))), 1, 'CIE-2: el final de esta versión');
select usar_version('SIC805', md5('SIC805-v1')::uuid, md5('v805')::uuid);
select is((select hecho from finales where folio_id = md5('SIC805')::uuid), null, 'COT-8, CIE-2: con otra versión se crea otro final');
select is((select jsonb_array_length(jsonb_path_query_array(consultar_folio('SIC805'), '$.archivos[*] ? (@.tipo == "final")'))), 0, 'CIE-2: y el anterior ya no se ofrece');


-- Lo cancelado en otra versión ya no regresa nada: lo dice.
select pg_temp.entrar('vendedor');
select cancelar('SIC802', jsonb_build_array(jsonb_build_object('partida', md5('SIC802pala')::uuid, 'cantidad', 4)), md5('antes')::uuid);
select reactivar('SIC802', array[md5('antes')::uuid]);
select pg_temp.guardar('SIC802', 'v2-802', pg_temp.datos('SIC802', 'SIC802pala', '{"cantidad": 1}'));
select throws_like($$select reactivar('SIC802', array[md5('antes')::uuid])$$, 'Se canceló en otra versión%',
  'VEN-2: no dice que reactivó lo de otra versión');
-- El PDF que se pide es el de su versión, aunque ya no esté en uso.
select is(datos_cotizacion('SIC802', 1) ->> 'ruta', ruta_cotizacion('SIC802', 1), 'COT-6: el PDF es el de la versión que se pide');

-- Un producto sin cantidad se quita, y su entrega llega después.
select pg_temp.guardar('SIC802', 'v3-802', jsonb_insert(pg_temp.datos('SIC802'), '{partidas,-1}', '{"nombre": "FLETE", "cantidad": null}', true));
create temp table flete as select partida_id as id from partidas_estado
  where folio_id = md5('SIC802')::uuid and descripcion = 'FLETE';
select pg_temp.guardar('SIC802', 'v4-802', datos || jsonb_build_object('partidas', jsonb_build_array(datos -> 'partidas' -> 0))) from (select pg_temp.datos('SIC802') as datos) x;
reset role;
insert into entregas (id, folio_id, entregada_en) values (md5('tarde')::uuid, md5('SIC802')::uuid, now());
insert into entrega_partidas select md5('SIC802')::uuid, md5('tarde')::uuid, id, null from flete;
select pg_temp.entrar('vendedor');
select is((select p -> 'entregado' from jsonb_array_elements(folio_por_modificar('SIC802') -> 'partidas') p
  where p ->> 'nombre' = 'FLETE'), 'null', 'COT-7: lo entregado sin cantidad sigue sin cantidad');
select usar_version('SIC802', md5('v3-802')::uuid, md5('v4-802')::uuid);
select is((select numero from versiones where id = (select version_vigente_id from folios where folio = 'SIC802')), 3,
  'COT-8: y se puede volver a la versión que lo tenía');

select * from finish();
rollback;
