-- ADM-1: usuarios y envíos con error (#29), como los usa la API.
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.ser(quien text) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', md5(quien)::uuid, 'role', 'authenticated')::text, true);
  select set_config('role', 'authenticated', true);
$$;
create function pg_temp.servidor() returns void language sql as
  $$ select set_config('role', 'postgres', true) $$;
grant execute on function pg_temp.ser(text), pg_temp.servidor() to authenticated;

-- Nadie más que el acceso total, aunque llame a la base por fuera de la app.
create function pg_temp.sin_permiso(quien text) returns setof text language plpgsql as $$
declare llamada text;
begin
  perform pg_temp.ser(quien);
  foreach llamada in array array[
    'select administracion()',
    $q$select alta_de_usuario(gen_random_uuid(), 'intruso', 'total', 'inventada')$q$,
    $q$select cambiar_usuario(md5('operador')::uuid, permiso => 'total')$q$,
    $q$select cambiar_usuario(md5('vendedor')::uuid, contrasena => 'inventada2')$q$,
    $q$select cambiar_usuario(md5('desactivado')::uuid, activo => true)$q$,
    'select reintentar_envio(gen_random_uuid())'
  ] loop
    return next throws_ok(llamada, '42501', null, 'ADM-1: ' || quien || ' no puede: ' || llamada);
  end loop;
  perform pg_temp.servidor();
end $$;
select pg_temp.sin_permiso('operador');
select pg_temp.sin_permiso('desactivado');

-- Entrar anota cuándo y en qué equipo.
select pg_temp.ser('operador');
select is(entrar('Android'), 'operador', 'ADM-1: entrar dice el permiso');
select is_empty('select 1 from accesos', 'ADM-1: el operador no ve los accesos');
select pg_temp.ser('desactivado');
select is(entrar('Mac'), null, 'ADM-1: desactivado no entra');
select pg_temp.servidor();
select results_eq('select usuario, equipo from accesos', $$values (md5('operador')::uuid, 'Android')$$,
  'ADM-1: queda el acceso de quien entró, no del desactivado');

-- Alta.
select pg_temp.ser('vendedor');
select lives_ok($$select alta_de_usuario(md5('nuevo')::uuid, ' Nuevo.1 ', 'operador', 'secreta 8')$$, 'ADM-1: da de alta');
select throws_ok($$select alta_de_usuario(gen_random_uuid(), 'NUEVO.1', 'operador', 'inventada')$$, 'P0001', 'Ya existe ese usuario');
select throws_ok($$select alta_de_usuario(gen_random_uuid(), 'otro', 'operador', 'corta12')$$, 'P0001', 'La contraseña lleva 8 caracteres o más');
select throws_ok($$select alta_de_usuario(gen_random_uuid(), 'otro', 'operador', null)$$, 'P0001', 'La contraseña lleva 8 caracteres o más');
select throws_ok($$select alta_de_usuario(gen_random_uuid(), 'otro', 'operador', repeat('ñ', 37))$$, 'P0001', 'La contraseña es demasiado larga');
select throws_like(format('select alta_de_usuario(gen_random_uuid(), %L, ''operador'', ''inventada'')', malo), 'El usuario lleva%',
  'ADM-1: no acepta el usuario ' || coalesce(malo, 'nulo'))
  from unnest(array['josé', 'a b', 'a@b', '.a', 'a..b', '', null, repeat('a', 31)]) malo;
select throws_ok($$select alta_de_usuario(gen_random_uuid(), 'otro', 'dueño', 'inventada')$$, '23514', null, 'ADM-1: solo hay dos permisos');
select pg_temp.servidor();
select results_eq($$select permiso, activo, s.encrypted_password = extensions.crypt('secreta 8', s.encrypted_password)
    from usuarios u join auth.users s using (id) where s.email = 'nuevo.1@sicam.internal'$$,
  $$values ('operador', true, true)$$, 'ADM-1: queda activo, con su permiso y contraseña');
select isnt_empty($$select 1 from auth.identities i join auth.users s on s.id = i.user_id
  where s.email = 'nuevo.1@sicam.internal'$$, 'ADM-1: puede entrar con contraseña');

select pg_temp.ser('vendedor');
select lives_ok($$select alta_de_usuario(md5('nuevo')::uuid, 'nuevo.1', 'total', 'secreta 9')$$,
  'ADM-1: repetir el alta no la duplica');
select is((select u ->> 'permiso' from jsonb_array_elements(administracion() -> 'usuarios') u where u ->> 'usuario' = 'nuevo.1'),
  'total', 'ADM-1: y queda lo último que se pidió');
select throws_ok($$select alta_de_usuario(md5('nuevo')::uuid, 'nuevo.2', 'total', 'secreta 9')$$, 'P0001', 'Ya se guardó como nuevo.1');
select pg_temp.servidor();

-- Cambios.
insert into auth.sessions (id, user_id) values (md5('suya')::uuid, md5('operador')::uuid);
select pg_temp.ser('vendedor');
select lives_ok($$select cambiar_usuario(md5('operador')::uuid, contrasena => 'otra inventada')$$, 'ADM-1: cambia la contraseña');
select throws_ok($$select cambiar_usuario(md5('operador')::uuid, permiso => 'total', contrasena => 'corta12')$$,
  'P0001', 'La contraseña lleva 8 caracteres o más');
select pg_temp.servidor();
select ok((select encrypted_password = extensions.crypt('otra inventada', encrypted_password)
  from auth.users where id = md5('operador')::uuid), 'ADM-1: entra con la nueva');
select is((select permiso from usuarios where id = md5('operador')::uuid), 'operador', 'ADM-1: todo o nada');
select ok((select not_after <= now() from auth.sessions where id = md5('suya')::uuid),
  'ADM-1: quien entró con la contraseña anterior vuelve a entrar');

select pg_temp.ser('vendedor');
select throws_ok($$select cambiar_usuario(md5('vendedor')::uuid, activo => false)$$, 'P0001', 'No puedes desactivar tu propio usuario');
select throws_ok($$select cambiar_usuario(md5('vendedor')::uuid, permiso => 'operador')$$, 'P0001', 'No puedes quitarte el permiso total');
select lives_ok($$select cambiar_usuario(md5('operador')::uuid, activo => false)$$, 'ADM-1: desactiva');
select pg_temp.ser('operador');
select throws_ok('select cambios_sin_senal()', '42501', null, 'ADM-1: desactivado, deja de recibir datos con la sesión abierta');
select is_empty('select 1 from folios', 'ADM-1: desactivado, no lee folios');
select pg_temp.ser('vendedor');
select throws_ok($$select cambiar_usuario(md5('operador')::uuid, permiso => 'operador', vigente => '{"permiso": "total"}')$$,
  'P0001', 'El usuario cambió después. No se deshizo.');
select lives_ok($$select cambiar_usuario(md5('operador')::uuid, activo => true, vigente => '{"activo": false}')$$, 'ADM-1: reactiva');
select pg_temp.servidor();
select is((select banned_until from auth.users where id = md5('operador')::uuid), null, 'ADM-1: reactivado, vuelve a entrar');
select is((select count(*)::int from cambios where tabla = 'usuarios' and usuario = md5('vendedor')::uuid and despues ->> 'activo' = 'false'),
  1, 'ADM-1: queda quién lo desactivó');

-- Un envío que falla.
create temp table envio as select md5('un costo')::uuid as clave, jsonb_build_object('funcion', 'guardar_costo',
  'folio', 'SIC802', 'motivo', 'El producto no es de este folio', 'equipo', 'Android') as datos;
grant select on envio to authenticated;
create function pg_temp.errores() returns jsonb language plpgsql as $$
begin
  perform pg_temp.ser('vendedor');
  return administracion() -> 'errores';
end $$;
grant execute on function pg_temp.errores() to authenticated;
select pg_temp.ser('operador');
select lives_ok('select reportar_envio(clave, datos) from envio', 'ADM-1: el celular dice que no pudo enviar');
select reportar_envio(clave, datos) from envio;
select is_empty('select 1 from bitacora', 'ADM-1: el operador no lee los errores');
select throws_ok($$select reportar_envio(gen_random_uuid(), '{"funcion": "pdf_final", "motivo": "x"}')$$, 'P0001', 'Envío desconocido');
select is(pg_temp.errores() -> 0 #- '{id}' #- '{desde}', '{"folio": "SIC802", "funcion": "guardar_costo", "usuario": "operador",
  "equipo": "Android", "motivo": "El producto no es de este folio", "intentos": 2, "pedido": false}'::jsonb,
  'ADM-1: se ve una vez, con folio, usuario, motivo y cuántos intentos');

-- Otra persona no cambia ni resuelve un envío ajeno.
select reportar_envio(clave, '{}') from envio;
select reportar_envio(clave, datos || '{"motivo": "ajeno"}') from envio;
select is(pg_temp.errores() -> 0 ->> 'motivo', 'El producto no es de este folio', 'ADM-1: solo quien lo hizo lo reporta');

create temp table visto (huella text);
grant all on visto to authenticated;
select pg_temp.ser('operador');
insert into visto select cambios_sin_senal() ->> 'huella';
select is(por_reintentar(), '[]', 'ADM-1: nada por reintentar');
select is(cambios_sin_senal() ->> 'permiso', 'operador', 'ADM-1: la app se entera si cambia su permiso');
select pg_temp.ser('vendedor');
select lives_ok($$select reintentar_envio((administracion() #>> '{errores,0,id}')::uuid)$$, 'ADM-1: pide reintentar');
select is(por_reintentar(), '[]', 'ADM-1: no se le pide a otro');
select is(pg_temp.errores() #> '{0,pedido}', 'true', 'ADM-1: sigue a la vista, como pedido, hasta que llegue');
select pg_temp.ser('operador');
select is((select cambios_sin_senal(huella) -> 'reintentos' from visto), (select jsonb_build_array(clave) from envio),
  'ADM-1: el celular se entera la próxima vez que pregunta');
select reportar_envio(clave, datos) from envio;
select is(por_reintentar(), '[]', 'ADM-1: si vuelve a fallar, se puede pedir otra vez');
select is(pg_temp.errores() #> '{0,pedido}', 'false', 'ADM-1: y vuelve a verse como error');

-- Al llegar se quita solo, sin que nadie lo diga.
select pg_temp.servidor();
insert into costos (id, partida_id, registrado_en) select clave, (select partida_id from version_partidas limit 1), now() from envio;
select is(pg_temp.errores(), '[]', 'ADM-1: al llegar, se quita de la lista');
select pg_temp.ser('operador');
select reportar_envio(clave, datos) from envio;
select is(pg_temp.errores(), '[]', 'ADM-1: si llegó y solo se perdió la respuesta, no es un error');

-- Lo que el equipo ya no va a enviar.
select pg_temp.ser('operador');
select reportar_envio(md5('otro')::uuid, datos) from envio;
select is(jsonb_array_length(pg_temp.errores()), 1, 'ADM-1: otro envío con error');
select pg_temp.ser('operador');
select reportar_envio(md5('otro')::uuid, '{}');
select is(pg_temp.errores(), '[]', 'ADM-1: lo que ya no se envía, se quita');

select pg_temp.servidor();
update usuarios set activo = false where id = md5('operador')::uuid;
select pg_temp.ser('operador');
select throws_ok('select reportar_envio(clave, datos) from envio', '42501', null, 'ADM-1: desactivado no reporta');

-- Administración se entera sola.
select pg_temp.servidor();
set constraints all immediate;
set constraints all deferred;
create temp table antes as select numero from cambios_de_venta;
update bitacora set intentos = intentos + 1 where clave = md5('otro')::uuid;
set constraints all immediate;
select is((select numero from cambios_de_venta), (select numero from antes), 'ADM-1: un intento más no avisa');
update bitacora set error = 'otro' where clave = md5('otro')::uuid;
select is((select numero from cambios_de_venta), (select numero + 1 from antes), 'ADM-1: un motivo nuevo avisa');
update usuarios set activo = true where id = md5('operador')::uuid;
select is((select numero from cambios_de_venta), (select numero + 2 from antes), 'ADM-1: un usuario que cambia avisa');

select * from finish();
rollback;
