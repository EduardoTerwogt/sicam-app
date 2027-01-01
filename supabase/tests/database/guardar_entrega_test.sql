-- ENT-2, ENT-3: guardar una entrega con su evidencia, todo o nada.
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
create function pg_temp.datos(piezas numeric default 3) returns jsonb language sql as $$
  select jsonb_build_object('folio', 'SIC801', 'fecha', '2026-12-30T18:00:00Z', 'recibe', ' sr.  nuevo ',
    'telefono', '55', 'comentarios', ' ',
    'partidas', jsonb_build_array(jsonb_build_object('id', md5('SIC801cemento')::uuid, 'cantidad', piezas)),
    'archivos', jsonb_build_array('firma-' || md5('f') || '.png', 'foto1-' || md5('1') || '.jpg',
      'foto2-' || md5('2') || '.jpg'))
$$;
create function pg_temp.subir(entrega text, archivo text) returns void language sql as $$
  insert into storage.objects (bucket_id, name)
    values ('archivos', 'SIC801/entrega-' || md5(entrega)::uuid || '/' || archivo)
$$;

grant execute on all functions in schema pg_temp to authenticated;

select pg_temp.ser('operador');
select throws_ok($$select guardar_entrega(md5('nueva')::uuid, pg_temp.datos())$$, 'P0001',
  'Faltan la firma o las fotos', 'ENT-3: sin los archivos ya guardados no se registra');
select lives_ok($$select pg_temp.subir('nueva', a) from jsonb_array_elements_text(pg_temp.datos() -> 'archivos') a$$,
  'ENT-3: el operador guarda la firma y las fotos');
select throws_ok($$select pg_temp.subir('nueva', 'final-' || md5('x') || '.pdf')$$, '42501', null,
  'ENT-3: no puede guardar otra cosa');
select throws_ok($$insert into storage.objects (bucket_id, name)
    values ('archivos', 'SIC999/entrega-' || md5('x')::uuid || '/firma-' || md5('f') || '.png')$$, '42501', null,
  'ENT-3: ni en un folio que no existe');

select throws_ok(format('select guardar_entrega(md5(''nueva'')::uuid, pg_temp.datos() || %L)', cambio), 'P0001',
    mensaje, 'ENT-3: ' || mensaje)
  from (values ('{"recibe": " "}', 'Falta quién recibe'), ('{"telefono": ""}', 'Falta el teléfono'),
    ('{"fecha": null}', 'Falta la fecha'), ('{"partidas": []}', 'Falta cuántas piezas'),
    ('{"folio": "SIC999"}', 'No existe el folio'),
    ('{"archivos": []}', 'Faltan la firma o las fotos')) x (cambio, mensaje);
select throws_ok($$select guardar_entrega(md5('nueva')::uuid, pg_temp.datos(0))$$, 'P0001', 'Falta cuántas piezas',
  'ENT-2: cero piezas no es una entrega');
select throws_ok(format('select guardar_entrega(md5(''nueva'')::uuid, pg_temp.datos() || %L)',
    jsonb_build_object('partidas', jsonb_build_array(jsonb_build_object('id', md5(ajena)::uuid, 'cantidad', 1)))),
    'P0001', 'Un producto no es de este folio', 'ENT-2: rechaza ' || ajena)
  from unnest(array['SIC802pala', 'SIC801nota']) ajena;

select lives_ok($$select guardar_entrega(md5('nueva')::uuid, pg_temp.datos())$$, 'ENT-2: guarda una parte');
select lives_ok($$select guardar_entrega(md5('nueva')::uuid, pg_temp.datos() || '{"fecha": "2026-12-30T19:00:00Z"}')$$,
  'ENT-3: repetir el envío no falla');
select throws_ok($$select guardar_entrega(md5('nueva')::uuid, pg_temp.datos(2))$$, 'SIC01',
  'Ya se había guardado, sin tus últimos cambios', 'ENT-3: con otros datos lo dice');
select is((select falta from partidas_estado where partida_id = md5('SIC801cemento')::uuid), 4::numeric,
  'ENT-2: de 7 pendientes quedan 4: se contó una sola vez');
select results_eq($$select recibe, telefono, comentarios, entregada_en, creado_por from entregas
    where id = md5('nueva')::uuid$$,
  $$values ('SR. NUEVO', '55', null::text, '2026-12-30T18:00:00Z'::timestamptz, md5('operador')::uuid)$$,
  'ENT-3: quién recibe, la hora real y quién entregó');
select results_eq($$select tipo from archivos where entrega_id = md5('nueva')::uuid order by ruta$$,
  array['firma', 'foto', 'foto'], 'ENT-3: quedan anotadas la firma y las fotos');

-- ENT-4: el comprobante llega con la firma y las fotos.
create function pg_temp.con_comprobante() returns jsonb language sql as $$
  select jsonb_set(pg_temp.datos(1), '{archivos,3}', to_jsonb('comprobante-' || md5('c') || '.pdf'))
$$;
select lives_ok($$select pg_temp.subir('con', a)
  from jsonb_array_elements_text(pg_temp.con_comprobante() -> 'archivos') a$$,
  'ENT-4: el operador guarda el comprobante');
select lives_ok($$select guardar_entrega(md5('con')::uuid, pg_temp.con_comprobante())$$,
  'ENT-4: guarda la entrega con su comprobante');
select results_eq($$select tipo, ruta like '%/comprobante-' || md5('c') || '.pdf' from archivos
    where entrega_id = md5('con')::uuid order by ruta$$,
  $$values ('comprobante', true), ('firma', false), ('foto', false), ('foto', false)$$,
  'ENT-4: queda anotado');

-- ENT-3: de dos a cinco fotos.
create function pg_temp.con_fotos(fotos text[]) returns jsonb language sql as $$
  select jsonb_set(pg_temp.datos(1), '{archivos}', jsonb_build_array('firma-' || md5('f') || '.png')
    || (select jsonb_agg('foto' || f || '-' || md5(f || repetida) || '.jpg')
      from (select f, row_number() over (partition by f) repetida from unnest(fotos) f) x))
$$;
select throws_ok($$select pg_temp.subir('cinco', 'foto6-' || md5('6') || '.jpg')$$, '42501', null,
  'ENT-3: no hay lugar para una sexta foto');
select lives_ok($$select pg_temp.subir('cinco', a)
  from jsonb_array_elements_text(pg_temp.con_fotos('{1,2,3,4,5,5}') -> 'archivos') a$$,
  'ENT-3: el operador guarda las fotos adicionales');
select throws_ok(format('select guardar_entrega(md5(''cinco'')::uuid, pg_temp.con_fotos(%L))', fotos), 'P0001',
    mensaje, 'ENT-3: rechaza las fotos ' || fotos)
  from (values ('{1}', 'Faltan la firma o las fotos'), ('{1,3}', 'Faltan la firma o las fotos'),
    ('{1,2,3,4,5,5}', 'Son cinco fotos como máximo')) x (fotos, mensaje);
select lives_ok($$select guardar_entrega(md5('cinco')::uuid, pg_temp.con_fotos('{1,2,3,4,5}'))$$,
  'ENT-3: guarda la entrega con cinco fotos');
select is((select count(*) from archivos where entrega_id = md5('cinco')::uuid and tipo = 'foto'), 5::bigint,
  'ENT-3: quedan anotadas las cinco');

select pg_temp.ser('desactivado');
select throws_ok($$select guardar_entrega(md5('otra')::uuid, pg_temp.datos())$$, '42501',
  'No tienes permiso para entregar', 'ADM-1: desactivado no entrega');
select throws_ok($$select pg_temp.subir('otra', 'firma-' || md5('f') || '.png')$$, '42501', null,
  'ADM-1: desactivado no guarda archivos');

select * from finish();
rollback;
