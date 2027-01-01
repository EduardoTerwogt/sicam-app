-- Cotizar sin señal (#94). El celular con acceso total guarda productos, clientes y precios, y manda después
-- lo que cotizó, con su hora real.

-- Todo lo que hace falta para cotizar. Nulo si nada cambió desde "conocida", la huella de la última respuesta.
-- ponytail: si algo cambia se manda completo; con 2,500 productos son unos 100 KB comprimidos. Si llega a
-- pesar, mandar solo lo que cambió, como "cambios_sin_senal".
create function catalogo_sin_senal(conocida text default null) returns jsonb
language plpgsql stable set search_path = '' as $$
declare datos jsonb; huella text;
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para cotizar' using errcode = '42501';
  end if;
  select jsonb_build_object(
    'productos', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id', p.id, 'nombre', p.descripcion, 'veces', coalesce(c.veces, 0), 'unitario', (
          select unitario from public.precios_producto where producto_id = p.id order by creado_en desc limit 1)
      ) order by p.id), '[]')
      from public.productos p left join (
        select producto_id, count(distinct folio_id) as veces from public.version_partidas group by producto_id
      ) c on c.producto_id = p.id
      where p.unida_a is null),
    'empresas', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id', e.id, 'nombre', e.nombre, 'iva_usual', e.iva_usual, 'usada_en', ultima.creado_en,
        'ultima', jsonb_build_object('obra', ultima.obra_id, 'contacto', ultima.contacto_id),
        'obras', (select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'nombre', o.nombre, 'contactos',
            (select coalesce(jsonb_agg(oc.contacto_id order by oc.contacto_id), '[]') from public.obra_contactos oc
              where oc.obra_id = o.id and oc.quitado_en is null)) order by o.nombre, o.id), '[]')
          from public.obras o where o.empresa_id = e.id and o.unida_a is null),
        'contactos', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'nombre', c.nombre,
            'correo', c.correo, 'telefono', c.telefono) order by c.nombre, c.id), '[]')
          from public.contactos c where c.empresa_id = e.id and c.unida_a is null)
      ) order by e.id), '[]')
      from public.empresas e left join lateral (
        select v.creado_en, v.obra_id, v.contacto_id from public.versiones v
        where v.empresa_id = e.id order by v.creado_en desc limit 1
      ) ultima on true
      where e.unida_a is null)
  ) into datos;
  huella := md5(datos::text);
  if huella = conocida then return null; end if;
  -- "hasta": hasta cuándo conoce los precios.
  return datos || jsonb_build_object('huella', huella, 'hasta', now());
end $$;
revoke execute on function catalogo_sin_senal(text) from public, anon, authenticated;
grant execute on function catalogo_sin_senal(text) to authenticated;

-- Igual que antes, y de una cotización que llega tarde: el precio entra con la hora en que se cotizó, y el que
-- solo se tomó de la copia del celular no regresa al catálogo uno que ya cambió.
create or replace function precio_al_catalogo() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  -- La hora real, no la de la operación: el mismo producto puede venir dos veces.
  hora timestamptz := coalesce(nullif(current_setting('sicam.cotizada_en', true), '')::timestamptz, now())
    + (clock_timestamp() - now());
  conocidos timestamptz := coalesce(nullif(current_setting('sicam.precios_al', true), '')::timestamptz, 'infinity');
begin
  insert into public.precios_producto (producto_id, unitario, creado_en, folio_id)
    select r.producto_id, new.unitario, hora, r.folio_id
    from public.version_partidas r
    where r.version_id = new.version_id and r.partida_id = new.partida_id and new.unitario > 0
      and new.unitario is distinct from (select unitario from public.precios_producto
        where producto_id = r.producto_id and creado_en <= hora order by creado_en desc limit 1)
      and new.unitario is distinct from (select unitario from public.precios_producto
        where producto_id = r.producto_id and creado_en <= conocidos order by creado_en desc limit 1)
      and not exists (select from public.partida_precios o
        where o.partida_id = new.partida_id and o.version_id <> new.version_id and o.unitario = new.unitario);
  return null;
end $$;

-- El dato es el que tenía la copia del celular y alguien lo cambió después: vale el cambio, no la copia.
create function de_la_copia(de_tabla text, cual uuid, campo text, valor text) returns boolean
language sql stable set search_path = '' as $$
  select coalesce((
    select c.antes ->> campo = valor from public.cambios c
    where c.tabla = de_tabla and c.antes ->> 'id' = cual::text
      and c.creado_en > nullif(current_setting('sicam.precios_al', true), '')::timestamptz
      and c.antes ->> campo is distinct from c.despues ->> campo
    order by c.id limit 1
  ), false)
$$;
revoke execute on function de_la_copia(text, uuid, text, text) from public, anon, authenticated;

-- Igual que antes, pero lo que venía de la copia no reemplaza lo que ya cambió.
create or replace function resolver_cliente(datos jsonb, out empresa uuid, out obra uuid, out contacto uuid)
language plpgsql set search_path = '' as $$
declare
  nombre_empresa text := public.nombre_limpio(datos #>> '{empresa,nombre}');
  nombre_obra text := public.nombre_limpio(datos #>> '{obra,nombre}');
  nombre_contacto text := public.nombre_limpio(datos #>> '{contacto,nombre}');
  correo_nuevo text := nullif(btrim(datos #>> '{contacto,correo}'), '');
  telefono_nuevo text := nullif(btrim(datos #>> '{contacto,telefono}'), '');
begin
  empresa := datos #>> '{empresa,id}';
  obra := datos #>> '{obra,id}';
  contacto := datos #>> '{contacto,id}';
  if empresa is null and nombre_empresa is null then raise exception 'Falta la empresa'; end if;
  if contacto is null and nombre_contacto is null then raise exception 'Falta el contacto'; end if;
  if telefono_nuevo is null then raise exception 'Falta el teléfono'; end if;

  -- Primero el nombre idéntico: PEÑA y PENA pueden ser dos.
  if empresa is null then
    select public.empresa_vigente(id) into empresa from public.empresas
      where public.nombre_simple(nombre) = public.nombre_simple(nombre_empresa)
      order by upper(btrim(nombre)) <> nombre_empresa, unida_a is not null limit 1;
  end if;
  if empresa is null then
    insert into public.empresas (nombre) values (nombre_empresa) returning id into empresa;
  end if;
  update public.empresas set iva_usual = (datos ->> 'con_iva')::boolean
    where id = empresa and not public.de_la_copia('empresas', empresa, 'iva_usual', datos ->> 'con_iva');

  if obra is null and nombre_obra is not null then
    select id into obra from public.obras
      where empresa_id = empresa and public.nombre_simple(nombre) = public.nombre_simple(nombre_obra)
      order by upper(btrim(nombre)) <> nombre_obra, unida_a is not null limit 1;
    if obra is null then
      insert into public.obras (empresa_id, nombre) values (empresa, nombre_obra) returning id into obra;
    end if;
  end if;

  if contacto is null then
    select id into contacto from public.contactos
      where empresa_id = empresa and public.nombre_simple(nombre) = public.nombre_simple(nombre_contacto)
      order by upper(btrim(nombre)) <> nombre_contacto, unida_a is not null limit 1;
  end if;
  if contacto is null then
    insert into public.contactos (empresa_id, nombre) values (empresa, nombre_contacto)
      returning id into contacto;
  end if;
  -- Dejar el correo vacío no borra el que ya se tenía, igual que hoy.
  update public.contactos set
    correo = case when public.de_la_copia('contactos', contacto, 'correo', correo_nuevo) then correo
      else coalesce(correo_nuevo, correo) end,
    telefono = case when public.de_la_copia('contactos', contacto, 'telefono', telefono_nuevo) then telefono
      else telefono_nuevo end
    where id = contacto;
  if obra is not null then
    insert into public.obra_contactos (obra_id, contacto_id) values (obra, contacto)
      on conflict (obra_id, contacto_id) do update set quitado_en = null;
  end if;
end $$;

-- Igual que antes. Del celular trae además "precios_al", hasta cuándo su copia conocía precios y clientes, y si se
-- hizo sin señal, "fecha", la hora real. "folio" y "total" son para verla en el celular. Nada de eso cambia la cotización.
create or replace function guardar_cotizacion(clave uuid, datos jsonb) returns text
language plpgsql security definer set search_path = '' as $$
declare
  -- Sin los id del cliente: al reabrir la app pueden faltar, y es la misma cotización.
  huella_nueva text := md5((datos - '{fecha,precios_al,folio,total}'::text[]
    #- '{empresa,id}' #- '{obra,id}' #- '{contacto,id}')::text);
  huella_anterior text;
  folio_guardado text;
  cliente record;
  version uuid := gen_random_uuid();
  -- Un celular con la hora adelantada no la deja en el futuro.
  hora timestamptz := least(coalesce((datos ->> 'fecha')::timestamptz, now()), now());
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para cotizar' using errcode = '42501';
  end if;
  perform pg_advisory_xact_lock(hashtext('guardar_cotizacion')); -- Una a la vez: ni folios ni nombres se repiten.

  select f.folio, vp.huella into folio_guardado, huella_anterior
    from public.folios f
    join public.versiones v on v.folio_id = f.id and v.numero = 1
    join public.version_precios vp on vp.version_id = v.id
    where f.id = clave;
  if huella_anterior = huella_nueva then return folio_guardado; end if;
  if folio_guardado is not null then
    raise exception 'Ya se había generado como %, sin tus últimos cambios', folio_guardado
      using errcode = 'SIC01';
  end if;

  perform set_config('sicam.cotizada_en', hora::text, true),
    set_config('sicam.precios_al', coalesce(datos ->> 'precios_al', ''), true);
  select * into cliente from public.resolver_cliente(datos);
  insert into public.folios (id, numero, version_vigente_id)
    values (clave, coalesce((select a.numero from public.folios_apartados a where a.clave = guardar_cotizacion.clave),
      public.siguiente_numero()), version)
    returning folio into folio_guardado;
  insert into public.versiones (id, folio_id, numero, empresa_id, obra_id, contacto_id, creado_en)
    values (version, clave, 1, cliente.empresa, cliente.obra, cliente.contacto, hora);
  perform public.guardar_renglones(clave, version, datos, huella_nueva);
  return folio_guardado;
end $$;

-- Igual que antes, también con las cotizaciones.
create or replace function reportar_envio(clave uuid, datos jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare motivo text := left(nullif(btrim(datos ->> 'motivo'), ''), 300);
begin
  if public.permiso() is null then
    raise exception 'No tienes permiso para enviar' using errcode = '42501';
  end if;
  -- También si llegó y solo se perdió la respuesta.
  if motivo is null or exists (select from public.entregas where id = reportar_envio.clave)
    or exists (select from public.costos where id = reportar_envio.clave)
    or exists (select from public.maquinaria_estatus where id = reportar_envio.clave)
    or exists (select from public.folios where id = reportar_envio.clave) then
    update public.bitacora b set resuelto_en = now()
      where b.clave = reportar_envio.clave and b.usuario = auth.uid() and b.resuelto_en is null;
    return;
  end if;
  -- Otra operación, como "pdf_final", la escribe solo el servidor.
  if datos ->> 'funcion' is null
    or datos ->> 'funcion' not in ('guardar_entrega', 'guardar_costo', 'guardar_estatus', 'guardar_cotizacion') then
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
create trigger resolver_envio after insert on folios for each row execute function resolver_envio();
