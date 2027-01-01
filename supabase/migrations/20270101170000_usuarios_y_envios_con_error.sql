-- Administrar usuarios y envíos con error (#29). Todo exige acceso total aquí, no solo en la pantalla.

-- La última vez que cada quien abrió la app, y en qué.
create table accesos (
  usuario uuid primary key references usuarios,
  equipo text not null,
  entro_en timestamptz not null default now()
);
alter table accesos enable row level security;
create policy leer on accesos for select to authenticated using ((select public.permiso()) = 'total');
grant select on accesos to authenticated;
create trigger sin_borrar before delete on accesos for each statement execute function impedir();

-- Como "permiso", y anota el acceso.
create function entrar(equipo text) returns text
language plpgsql security definer set search_path = '' as $$
declare suyo text := public.permiso();
begin
  if suyo is not null then
    insert into public.accesos (usuario, equipo) values (auth.uid(), left(entrar.equipo, 40))
      on conflict (usuario) do update set equipo = excluded.equipo, entro_en = excluded.entro_en;
  end if;
  return suyo;
end $$;

-- Un envío que el servidor no aceptó, por su clave. Se resuelve solo al llegar.
alter table bitacora
  add column clave uuid unique,
  add column equipo text,
  add column reintentar_en timestamptz;

-- Lo dice el equipo que no pudo enviar. Sin motivo, ya no hace falta enviarlo.
create function reportar_envio(clave uuid, datos jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare motivo text := left(nullif(btrim(datos ->> 'motivo'), ''), 300);
begin
  if public.permiso() is null then
    raise exception 'No tienes permiso para enviar' using errcode = '42501';
  end if;
  -- También si llegó y solo se perdió la respuesta.
  if motivo is null or exists (select from public.entregas where id = reportar_envio.clave)
    or exists (select from public.costos where id = reportar_envio.clave)
    or exists (select from public.maquinaria_estatus where id = reportar_envio.clave) then
    update public.bitacora b set resuelto_en = now()
      where b.clave = reportar_envio.clave and b.usuario = auth.uid() and b.resuelto_en is null;
    return;
  end if;
  -- Otra operación, como "pdf_final", la escribe solo el servidor.
  if datos ->> 'funcion' is null
    or datos ->> 'funcion' not in ('guardar_entrega', 'guardar_costo', 'guardar_estatus') then
    raise exception 'Envío desconocido';
  end if;
  insert into public.bitacora as b (clave, folio_id, operacion, datos, equipo, error)
    values (reportar_envio.clave, (select id from public.folios where folio = datos ->> 'folio'),
      datos ->> 'funcion', jsonb_build_object('folio', left(datos ->> 'folio', 20)),
      left(datos ->> 'equipo', 40), motivo)
    on conflict on constraint bitacora_clave_key do update
      set error = excluded.error, equipo = excluded.equipo, intentos = b.intentos + 1,
        reintentar_en = null, resuelto_en = null
      where b.usuario = auth.uid();
end $$;

create function resolver_envio() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.bitacora set resuelto_en = now() where clave = new.id and resuelto_en is null;
  return null;
end $$;
create trigger resolver_envio after insert on entregas for each row execute function resolver_envio();
create trigger resolver_envio after insert on costos for each row execute function resolver_envio();
create trigger resolver_envio after insert on maquinaria_estatus for each row execute function resolver_envio();

-- El celular lo ve la próxima vez que pregunta.
create function reintentar_envio(envio uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para reintentar' using errcode = '42501';
  end if;
  update public.bitacora set reintentar_en = now()
    where id = envio and clave is not null and resuelto_en is null and reintentar_en is null;
end $$;

-- Los suyos que alguien pidió reintentar. Solo las claves: el operador no lee la bitácora.
create function por_reintentar() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(clave order by clave), '[]') from public.bitacora
  where usuario = auth.uid() and reintentar_en is not null and resuelto_en is null
$$;
create index on bitacora (usuario) where reintentar_en is not null and resuelto_en is null;

-- Lo que muestra Administración.
create function administracion() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para administrar' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'usuarios', (
      select jsonb_agg(jsonb_build_object(
        'id', u.id, 'usuario', split_part(s.email, '@', 1), 'permiso', u.permiso, 'activo', u.activo,
        'acceso', coalesce(a.entro_en, s.last_sign_in_at), 'equipo', a.equipo, 'yo', u.id = auth.uid()
      ) order by s.email)
      from public.usuarios u join auth.users s using (id) left join public.accesos a on a.usuario = u.id
    ),
    'errores', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id', b.id, 'folio', coalesce(f.folio, b.datos ->> 'folio'), 'funcion', b.operacion,
        'usuario', split_part(s.email, '@', 1), 'equipo', b.equipo, 'desde', b.creado_en,
        'motivo', b.error, 'intentos', b.intentos, 'pedido', b.reintentar_en is not null
      ) order by b.creado_en desc, b.id), '[]')
      from public.bitacora b join auth.users s on s.id = b.usuario left join public.folios f on f.id = b.folio_id
      where b.clave is not null and b.resuelto_en is null
    )
  );
end $$;

create function revisar_contrasena(contrasena text) returns void
language plpgsql immutable set search_path = '' as $$
begin
  if coalesce(length(contrasena), 0) < 8 then
    raise exception 'La contraseña lleva 8 caracteres o más';
  end if;
  -- De ahí en adelante no contaría.
  if octet_length(contrasena) > 72 then raise exception 'La contraseña es demasiado larga'; end if;
end $$;

-- Uno a la vez: si dos personas se quitaran el acceso total entre sí, no quedaría nadie.
create function turno_de_usuarios() returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform pg_advisory_xact_lock(hashtext('usuarios'));
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para administrar usuarios' using errcode = '42501';
  end if;
end $$;

-- Repetir la misma clave no duplica: si solo se perdió la respuesta, queda lo último que se pidió.
create function alta_de_usuario(clave uuid, usuario text, permiso text, contrasena text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  suyo text := lower(btrim(alta_de_usuario.usuario));
  correo text := suyo || '@sicam.internal';
  anterior text;
begin
  perform public.turno_de_usuarios();
  -- Con él se forma un correo interno.
  if suyo is null or suyo !~ '^[a-z0-9]([a-z0-9._-]{0,28}[a-z0-9])?$' or suyo ~ '\.\.' then
    raise exception 'El usuario lleva hasta 30 letras sin acento, números, puntos o guiones';
  end if;
  perform public.revisar_contrasena(contrasena);
  select email into anterior from auth.users where id = clave;
  if anterior = correo then
    perform public.cambiar_usuario(clave, permiso => alta_de_usuario.permiso, contrasena => alta_de_usuario.contrasena);
    return;
  elsif anterior is not null then
    raise exception 'Ya se guardó como %', split_part(anterior, '@', 1);
  end if;
  if exists (select from auth.users where email = correo) then
    raise exception 'Ya existe ese usuario';
  end if;
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
      raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
      confirmation_token, recovery_token, email_change, email_change_token_new)
    values ('00000000-0000-0000-0000-000000000000', clave, 'authenticated', 'authenticated',
      correo, extensions.crypt(contrasena, extensions.gen_salt('bf', 10)), now(),
      '{"provider": "email", "providers": ["email"]}', '{}', now(), now(), '', '', '', '');
  insert into auth.identities (provider_id, user_id, identity_data, provider, created_at, updated_at)
    values (clave, clave, jsonb_build_object('sub', clave, 'email', correo), 'email', now(), now());
  insert into public.usuarios (id, nombre, permiso) values (clave, upper(suyo), alta_de_usuario.permiso);
end $$;

-- Cambia solo lo que no venga nulo. Con "vigente", solo si sigue así: es para deshacer.
create function cambiar_usuario(
  quien uuid, permiso text default null, activo boolean default null, contrasena text default null,
  vigente jsonb default null
) returns void
language plpgsql security definer set search_path = '' as $$
declare actual public.usuarios;
begin
  perform public.turno_de_usuarios();
  select * into actual from public.usuarios where id = quien;
  if not found then raise exception 'Ese usuario no existe'; end if;
  if not to_jsonb(actual) @> coalesce(vigente, '{}') then
    raise exception 'El usuario cambió después. No se deshizo.';
  end if;
  if quien = auth.uid() and not coalesce(cambiar_usuario.activo, true) then
    raise exception 'No puedes desactivar tu propio usuario';
  end if;
  if quien = auth.uid() and cambiar_usuario.permiso <> 'total' then
    raise exception 'No puedes quitarte el permiso total';
  end if;
  update public.usuarios u set permiso = coalesce(cambiar_usuario.permiso, u.permiso),
    activo = coalesce(cambiar_usuario.activo, u.activo) where u.id = quien;
  if contrasena is not null then
    perform public.revisar_contrasena(contrasena);
    update auth.users set encrypted_password = extensions.crypt(contrasena, extensions.gen_salt('bf', 10)),
      updated_at = now() where id = quien;
    -- Quien entró con la anterior vuelve a entrar; quien la cambia se queda.
    update auth.sessions set not_after = now()
      where user_id = quien and id::text is distinct from auth.jwt() ->> 'session_id';
  end if;
end $$;

revoke execute on function resolver_envio(), revisar_contrasena(text), turno_de_usuarios()
  from public, anon, authenticated;
grant execute on function entrar(text), reportar_envio(uuid, jsonb), reintentar_envio(uuid),
  por_reintentar(), administracion(), alta_de_usuario(uuid, text, text, text),
  cambiar_usuario(uuid, text, boolean, text, jsonb) to authenticated;

-- Quien ve Administración se entera solo. Un intento más con el mismo motivo no avisa.
create constraint trigger avisar_de_envio after insert on bitacora
  deferrable initially deferred for each row when (new.clave is not null) execute function al_cambiar_venta();
create constraint trigger avisar_de_cambio_de_envio after update on bitacora
  deferrable initially deferred for each row
  when (new.clave is not null and (old.error, old.reintentar_en, old.resuelto_en)
    is distinct from (new.error, new.reintentar_en, new.resuelto_en))
  execute function al_cambiar_venta();
create constraint trigger avisar_de_usuario after insert or update on usuarios
  deferrable initially deferred for each row execute function al_cambiar_venta();

-- Igual que antes, más 'permiso' y 'reintentos'.
create or replace function cambios_sin_senal(conocida text default null) returns jsonb
language plpgsql stable set search_path = '' as $$
declare
  suya text[] := regexp_match(conocida, '^(\d{1,18}) ([0-9a-f-]{36}) (\w+)$');
  desde bigint;
  cuales uuid[];
  ultimo record;
  resto jsonb;
  huella_resto text;
begin
  -- Sin esto, un usuario desactivado recibiría todo vacío y parecería que no falta nada.
  if public.permiso() is null then
    raise exception 'No tienes permiso para ver entregas' using errcode = '42501';
  end if;
  resto := jsonb_build_object(
    'proveedores', (
      select coalesce(jsonb_agg(jsonb_build_object('id', id, 'nombre', nombre, 'ubicacion', ubicacion)
        order by nombre, id), '[]')
      from public.proveedores
    ),
    'avisos', (
      select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'folio', f.folio, 'detalle', a.detalle)
        order by a.creado_en, a.id), '[]')
      from public.avisos a join public.folios f on f.id = a.folio_id
      where a.tipo = 'entrega_repetida' and a.atendido_en is null and a.para = public.permiso()
    ),
    'permiso', public.permiso(),
    'reintentos', public.por_reintentar()
  );
  -- Solo entra en la huella, y el operador no la puede leer: no recibe nada nuevo.
  huella_resto := md5(concat(resto, (select numero from public.cambios_de_venta)));

  -- Un movimiento solo crece: si el suyo es menor o el folio no existe, es de otra base.
  if exists (select from public.folios_indice where folio_id = suya[2]::uuid and movimiento >= suya[1]::bigint) then
    desde := suya[1]::bigint;
  end if;
  select array_agg(i.folio_id order by i.movimiento) into cuales from (
    select folio_id, movimiento from public.folios_indice
    where movimiento > coalesce(desde, 0) order by movimiento limit 500
  ) i;
  if cuales is null and desde is not null and huella_resto = suya[3] then return null; end if;
  select folio_id, movimiento into ultimo from public.folios_indice where folio_id = cuales[cardinality(cuales)];

  -- Proveedores, avisos y reintentos, solo si cambiaron.
  return case when desde is null or huella_resto is distinct from suya[3] then resto else '{}' end || jsonb_build_object(
    'folios', public.folios_sin_senal(coalesce(cuales, '{}')),
    'parcial', desde is not null, -- Se suman a los que ya tiene; si no, los reemplazan.
    'siguen', exists (select from public.folios_indice where movimiento > ultimo.movimiento),
    'huella', concat_ws(' ', coalesce(ultimo.movimiento, desde, 0),
      coalesce(ultimo.folio_id::text, suya[2], 'nada'), huella_resto)
  );
end $$;
