-- Guardar una cotización (#11): todo o nada, con el folio asignado aquí.

-- Lo que se envió al generar el folio, para reconocer un reintento. Resume precios: por eso
-- vive en esta tabla, que el operador no lee.
alter table version_precios add column huella text;

-- "clave" la crea la app una vez por cotización: reenviarla regresa el mismo folio.
-- Sin id, el cliente o producto es nuevo; si alguien ya lo agregó con ese nombre, se usa ese.
create function guardar_cotizacion(clave uuid, datos jsonb) returns text
language plpgsql security definer set search_path = '' as $$
declare
  -- Sin los id del cliente: al reabrir la app pueden faltar, y es la misma cotización.
  huella_nueva text := md5((datos #- '{empresa,id}' #- '{obra,id}' #- '{contacto,id}')::text);
  huella_anterior text;
  folio_guardado text;
  empresa uuid := datos #>> '{empresa,id}';
  obra uuid := datos #>> '{obra,id}';
  contacto uuid := datos #>> '{contacto,id}';
  nombre_empresa text := public.nombre_limpio(datos #>> '{empresa,nombre}');
  nombre_obra text := public.nombre_limpio(datos #>> '{obra,nombre}');
  nombre_contacto text := public.nombre_limpio(datos #>> '{contacto,nombre}');
  correo_nuevo text := nullif(btrim(datos #>> '{contacto,correo}'), '');
  telefono_nuevo text := nullif(btrim(datos #>> '{contacto,telefono}'), '');
  version uuid := gen_random_uuid();
  partida uuid;
  producto uuid;
  precio numeric;
  renglon record;
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para cotizar' using errcode = '42501';
  end if;
  if empresa is null and nombre_empresa is null then raise exception 'Falta la empresa'; end if;
  if contacto is null and nombre_contacto is null then raise exception 'Falta el contacto'; end if;
  if telefono_nuevo is null then raise exception 'Falta el teléfono'; end if;
  if not jsonb_path_exists(datos, '$.partidas[*] ? (@.producto_id != null || @.nombre != null)') then
    raise exception 'Falta un producto';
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

  -- Primero el nombre idéntico: PEÑA y PENA pueden ser dos.
  if empresa is null then
    select public.empresa_vigente(id) into empresa from public.empresas
      where public.nombre_simple(nombre) = public.nombre_simple(nombre_empresa)
      order by upper(btrim(nombre)) <> nombre_empresa, unida_a is not null limit 1;
  end if;
  if empresa is null then
    insert into public.empresas (nombre) values (nombre_empresa) returning id into empresa;
  end if;
  update public.empresas set iva_usual = (datos ->> 'con_iva')::boolean where id = empresa;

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
  update public.contactos set correo = coalesce(correo_nuevo, correo), telefono = telefono_nuevo
    where id = contacto;
  if obra is not null then
    insert into public.obra_contactos (obra_id, contacto_id) values (obra, contacto)
      on conflict (obra_id, contacto_id) do update set quitado_en = null;
  end if;

  insert into public.folios (id, numero, version_vigente_id)
    select clave, coalesce(max(numero), 0) + 1, version from public.folios
    returning folio into folio_guardado;
  insert into public.versiones (id, folio_id, numero, empresa_id, obra_id, contacto_id)
    values (version, clave, 1, empresa, obra, contacto);
  insert into public.version_precios (version_id, con_iva, descuento_tipo, descuento, huella)
    values (version, (datos ->> 'con_iva')::boolean, datos ->> 'descuento_tipo',
      (datos ->> 'descuento')::numeric, huella_nueva);

  for renglon in
    select orden, (p ->> 'producto_id')::uuid as producto_id, public.nombre_limpio(p ->> 'nombre') as nombre,
      p ->> 'nota' as nota, (p ->> 'cantidad')::numeric as cantidad, (p ->> 'unitario')::numeric as unitario
    from jsonb_array_elements(datos -> 'partidas') with ordinality x (p, orden)
  loop
    producto := renglon.producto_id;
    if producto is null and renglon.nombre is not null then
      select id into producto from public.productos
        where public.nombre_simple(descripcion) = public.nombre_simple(renglon.nombre)
        order by upper(btrim(descripcion)) <> renglon.nombre, unida_a is not null limit 1;
      if producto is null then
        insert into public.productos (descripcion) values (renglon.nombre) returning id into producto;
      end if;
    end if;

    insert into public.partidas (folio_id) values (clave) returning id into partida;
    insert into public.version_partidas (folio_id, version_id, partida_id, orden, producto_id, nota, cantidad)
      values (clave, version, partida, renglon.orden, producto, renglon.nota, renglon.cantidad);
    continue when renglon.unitario is null;
    if producto is null then raise exception 'Una nota no lleva precio'; end if;
    insert into public.partida_precios (version_id, partida_id, unitario)
      values (version, partida, renglon.unitario);

    -- Un precio distinto actualiza el catálogo; cero es un regalo, no el precio nuevo.
    select unitario into precio from public.precios_producto
      where producto_id = producto order by creado_en desc limit 1;
    if renglon.unitario > 0 and precio is distinct from renglon.unitario then
      -- La hora real, no la de la operación: el mismo producto puede venir dos veces.
      insert into public.precios_producto (producto_id, unitario, creado_en)
        values (producto, renglon.unitario, clock_timestamp());
    end if;
  end loop;
  return folio_guardado;
end $$;

-- Mayúsculas y sin espacios de más, como se guarda en los catálogos. Vacío es nulo.
create function nombre_limpio(nombre text) returns text
language sql immutable set search_path = '' as $$
  select nullif(upper(regexp_replace(btrim(nombre), '\s+', ' ', 'g')), '')
$$;

revoke execute on function guardar_cotizacion(uuid, jsonb), nombre_limpio(text) from public, anon, authenticated;
grant execute on function guardar_cotizacion(uuid, jsonb) to authenticated;
