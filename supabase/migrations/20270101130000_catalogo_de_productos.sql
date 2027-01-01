-- Catálogo de productos (#16): consultar y corregir nombre, precio y costos. Solo acceso total.

-- De qué folio viene un precio. Vacío si se escribió en el catálogo. Sin precio: se le quitó.
alter table precios_producto add column folio_id uuid references folios;
alter table precios_producto alter column unitario drop not null;

-- Al corregir un costo cuenta como el más reciente aunque la compra sea anterior. Vacía si es el día
-- en que se registró.
alter table costos add column comprado_en date;

-- Un precio nuevo actualiza el catálogo, con su folio; cero es un regalo. Copiar el que la partida ya
-- tenía en otra versión no cuenta. "guardar_cotizacion" y "completar_precios" ya lo encuentran igual.
create function precio_al_catalogo() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.precios_producto (producto_id, unitario, creado_en, folio_id)
    -- La hora real, no la de la operación: el mismo producto puede venir dos veces.
    select r.producto_id, new.unitario, clock_timestamp(), r.folio_id
    from public.version_partidas r
    where r.version_id = new.version_id and r.partida_id = new.partida_id and new.unitario > 0
      and new.unitario is distinct from (select unitario from public.precios_producto
        where producto_id = r.producto_id order by creado_en desc limit 1)
      and not exists (select from public.partida_precios o
        where o.partida_id = new.partida_id and o.version_id <> new.version_id and o.unitario = new.unitario);
  return null;
end $$;
create trigger precio_al_catalogo after insert on partida_precios
  for each row execute function precio_al_catalogo();
create index on partida_precios (partida_id);

-- Lo que se cambia aquí aparece solo en los demás equipos con acceso total.
create constraint trigger avisar_de_venta after insert on precios_producto
  deferrable initially deferred for each row execute function al_cambiar_venta();
create constraint trigger avisar_de_cambio after update on productos
  deferrable initially deferred for each row when (old.descripcion <> new.descripcion)
  execute function al_cambiar_venta();

-- Todas las palabras deben estar, con errores pequeños. Sin texto, todos por nombre.
create function catalogo_productos(texto text, cuantos integer default 100)
returns table (id uuid, nombre text, unitario numeric, cotizacion text, folio_de_venta text, venta text, cambio text)
language plpgsql stable set search_path = '' as $$
declare buscadas text[] := public.palabras(texto);
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para ver productos' using errcode = '42501';
  end if;
  if buscadas = '{}' and btrim(texto) <> '' then return; end if; -- Un signo suelto no trae todo.
  return query
  with parecidas as materialized (
    select * from public.parecidas(buscadas, array(select distinct unnest(p.palabras) from public.productos p))
  ), elegidos as materialized (
    select p.id, p.descripcion, h.valor
    from public.productos p
    left join (
      select x.id, sum(x.valor) as valor, count(*) as cuantas from (
        select q.id, s.lugar, min(s.valor) as valor
        from public.productos q cross join lateral unnest(q.palabras) w (palabra) join parecidas s using (palabra)
        group by q.id, s.lugar
      ) x group by x.id
    ) h on h.id = p.id
    where p.unida_a is null and (buscadas = '{}' or h.cuantas = cardinality(buscadas))
    order by h.valor, p.descripcion limit cuantos
  )
  select e.id, e.descripcion, pp.unitario, public.fecha_corta(c.creado_en), v.folio,
    public.fecha_corta(v.entregada_en), public.fecha_corta(pp.creado_en)
  from elegidos e
  left join lateral (select x.unitario, x.creado_en from public.precios_producto x
    where x.producto_id = e.id order by x.creado_en desc limit 1) pp on true
  left join lateral (select max(ve.creado_en) as creado_en
    from public.version_partidas r join public.versiones ve on ve.id = r.version_id
    where r.producto_id = e.id) c on true
  left join lateral public.ultima_venta(e.id) v on true
  order by e.valor, e.descripcion;
end $$;

create function ultima_venta(producto uuid) returns table (folio text, entregada_en timestamptz)
language sql stable set search_path = '' as $$
  select f.folio, n.entregada_en
  from public.version_partidas r
  join public.entrega_partidas ep on ep.partida_id = r.partida_id and ep.cantidad is distinct from 0
  join public.entregas n on n.id = ep.entrega_id
  join public.folios f on f.id = n.folio_id
  where r.producto_id = producto
  order by n.entregada_en desc nulls last, f.numero desc limit 1
$$;

-- Solo los 100 precios y costos más recientes.
create function consultar_producto(cual uuid) returns jsonb
language plpgsql stable set search_path = '' as $$
declare datos jsonb;
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para ver productos' using errcode = '42501';
  end if;
  select jsonb_build_object(
    'id', p.id, 'nombre', p.descripcion,
    'cotizacion', (select jsonb_build_object('folio', f.folio, 'fecha', public.fecha_corta(v.creado_en))
      from public.version_partidas r join public.versiones v on v.id = r.version_id
      join public.folios f on f.id = r.folio_id
      where r.producto_id = p.id order by v.creado_en desc, f.numero desc limit 1),
    'venta', (select jsonb_build_object('folio', v.folio, 'fecha', public.fecha_corta(v.entregada_en))
      from public.ultima_venta(p.id) v),
    -- El primero es el vigente.
    'precios', (select coalesce(jsonb_agg(jsonb_build_object(
        'unitario', pp.unitario, 'fecha', public.fecha_corta(pp.creado_en), 'folio', f.folio, 'quien', u.nombre
      ) order by pp.creado_en desc), '[]')
      from (select * from public.precios_producto where producto_id = p.id order by creado_en desc limit 100) pp
      left join public.folios f on f.id = pp.folio_id
      left join public.usuarios u on u.id = pp.creado_por),
    'costos', (select coalesce(jsonb_agg(jsonb_build_object(
        'id', c.id, 'folio', f.folio, 'unitario', c.unitario_sin_iva, 'proveedor', pv.nombre,
        'fecha', public.fecha_corta(c.compra), 'cantidad', pe.pedido, 'cancelado', pe.cancelado, 'precio', pr.unitario
      ) order by c.compra desc nulls last, f.numero desc, pe.orden), '[]')
      from (
        select u.*, coalesce((u.comprado_en + time '12:00') at time zone 'America/Mexico_City', u.registrado_en) as compra
        from (select distinct partida_id from public.version_partidas where producto_id = p.id) r
        -- Corregir agrega otro: vale el último.
        cross join lateral (select * from public.costos where partida_id = r.partida_id
          order by registrado_en desc nulls last limit 1) u
        where u.unitario_sin_iva is not null -- Un costo deshecho.
        order by compra desc nulls last limit 100
      ) c
      join public.partidas_estado pe on pe.partida_id = c.partida_id
      join public.folios f on f.id = pe.folio_id
      left join public.partida_precios pr on pr.partida_id = c.partida_id and pr.version_id = f.version_vigente_id
      left join public.proveedores pv on pv.id = c.proveedor_id)
  ) into datos
  from public.productos p where p.id = cual and p.unida_a is null;
  if datos is null then raise exception 'Ese producto ya no está en el catálogo'; end if;
  return datos;
end $$;

-- "antes" es lo que se veía al editar: si otra persona ya lo cambió, no se pisa. Repetir el envío no
-- cambia nada. Ambos llevan nombre y unitario.
create function editar_producto(cual uuid, antes jsonb, datos jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  nombre_nuevo text := public.nombre_limpio(datos ->> 'nombre');
  precio_nuevo numeric := (datos ->> 'unitario')::numeric;
  nombre_actual text;
  precio_actual numeric;
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para editar productos' using errcode = '42501';
  end if;
  if nombre_nuevo is null then raise exception 'Falta el nombre'; end if;
  if not (precio_nuevo > 0 and precio_nuevo < 'Infinity') then
    raise exception 'El precio debe ser mayor que cero';
  end if;
  perform pg_advisory_xact_lock(hashtext('guardar_cotizacion')); -- Ahí también nacen nombres y precios.
  select descripcion into nombre_actual from public.productos where id = cual and unida_a is null;
  if nombre_actual is null then raise exception 'Ese producto ya no está en el catálogo'; end if;
  select unitario into precio_actual from public.precios_producto
    where producto_id = cual order by creado_en desc limit 1;

  if nombre_actual = nombre_nuevo and precio_actual is not distinct from precio_nuevo then return; end if;
  if nombre_actual is distinct from antes ->> 'nombre'
      or precio_actual is distinct from (antes ->> 'unitario')::numeric then
    raise exception 'Otra persona ya cambió este producto';
  end if;
  if nombre_nuevo <> nombre_actual and exists (select from public.productos where id <> cual
      and public.nombre_simple(descripcion) = public.nombre_simple(nombre_nuevo)) then
    raise exception 'Ya existe ese producto. Usa “Unir repetido”';
  end if;
  update public.productos set descripcion = nombre_nuevo where id = cual and descripcion <> nombre_nuevo;
  if precio_actual is distinct from precio_nuevo then
    insert into public.precios_producto (producto_id, unitario, creado_en) values (cual, precio_nuevo, clock_timestamp());
  end if;
end $$;

-- Agrega otro costo con la clave que creó la app: reenviarla no lo duplica. "anterior" es el que se
-- veía: si ya hay otro más reciente, no se pisa.
create function corregir_costo(clave uuid, anterior uuid, datos jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  suya uuid;
  vigente public.costos;
  su_proveedor text := public.nombre_limpio(datos ->> 'proveedor');
  compra date := (datos ->> 'fecha')::date;
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para corregir costos' using errcode = '42501';
  end if;
  if (jsonb_typeof(datos -> 'unitario') = 'number' and (datos ->> 'unitario')::numeric > 0) is not true then
    raise exception 'Falta el costo';
  end if;
  if su_proveedor is null then raise exception 'Falta el proveedor'; end if;
  if compra is null then raise exception 'Falta la fecha'; end if;
  if compra > (now() at time zone 'America/Mexico_City')::date then
    raise exception 'La fecha de compra no puede ser futura';
  end if;
  select partida_id into suya from public.costos where id = anterior;
  if suya is null then raise exception 'No existe ese costo'; end if;
  perform from public.partidas where id = suya for update; -- Uno a la vez.
  if exists (select from public.costos where id = clave) then return; end if;
  select * into vigente from public.costos where partida_id = suya
    order by registrado_en desc nulls last limit 1;
  if vigente.id <> anterior then raise exception 'Otra persona ya cambió este costo'; end if;

  insert into public.proveedores (nombre) values (su_proveedor) on conflict do nothing;
  insert into public.costos (id, partida_id, proveedor_id, unitario_sin_iva, comprado_en, registrado_en)
    select clave, suya, p.id, (datos ->> 'unitario')::numeric, compra,
      -- El celular que registró el anterior pudo tener el reloj adelantado.
      greatest(clock_timestamp(), vigente.registrado_en + interval '1 millisecond')
    from public.proveedores p where upper(btrim(p.nombre)) = su_proveedor;
end $$;

revoke execute on function precio_al_catalogo(), catalogo_productos(text, integer), ultima_venta(uuid),
  consultar_producto(uuid), editar_producto(uuid, jsonb, jsonb), corregir_costo(uuid, uuid, jsonb)
  from public, anon, authenticated;
grant execute on function catalogo_productos(text, integer), ultima_venta(uuid), consultar_producto(uuid),
  editar_producto(uuid, jsonb, jsonb), corregir_costo(uuid, uuid, jsonb) to authenticated;
