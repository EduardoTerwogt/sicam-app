-- Deshacer lo ya guardado (#118): un costo, un estatus o una cancelación. Se guarda como un cambio más; lo
-- anterior se conserva. "vigente" es la clave del cambio que se deshace: si alguien guardó otro después, no se
-- toca y contesta SIC02.

-- Deshacer el primer costo deja el producto sin costo: un renglón sin importe.
alter table costos alter column unitario_sin_iva drop not null, alter column iva drop not null,
  alter column unitario_con_iva drop not null;

create or replace function guardar_costo(clave uuid, datos jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  suya uuid := (datos ->> 'partida')::uuid;
  su_proveedor text := public.nombre_limpio(datos ->> 'proveedor');
  anterior record;
  -- Un equipo con la hora adelantada taparía los cambios que sigan.
  hecho timestamptz := least((datos ->> 'fecha')::timestamptz, now());
  quita boolean := datos ? 'vigente' and jsonb_typeof(datos -> 'unitario') = 'null';
begin
  if public.permiso() is null then
    raise exception 'No tienes permiso para registrar costos' using errcode = '42501';
  end if;
  if not exists (select from public.version_partidas v join public.folios f on f.id = v.folio_id
      where f.folio = datos ->> 'folio' and v.partida_id = suya and v.producto_id is not null) then
    raise exception 'El producto no es de este folio';
  end if;
  if not quita and (jsonb_typeof(datos -> 'unitario') = 'number' and (datos ->> 'unitario')::numeric > 0) is not true then
    raise exception 'Falta el costo';
  end if;
  if not quita and su_proveedor is null then raise exception 'Falta el proveedor'; end if;
  if datos ->> 'fecha' is null then raise exception 'Falta la fecha'; end if;
  perform from public.partidas where id = suya for update; -- Uno a la vez por producto.
  if exists (select from public.costos where id = clave) then return; end if;

  select id, registrado_en, unitario_sin_iva into anterior from public.costos where partida_id = suya
    order by registrado_en desc nulls last, id limit 1;
  if datos ? 'vigente' and anterior.id is distinct from (datos ->> 'vigente')::uuid then
    raise exception '%: el costo cambió después. No se deshizo.', datos ->> 'folio' using errcode = 'SIC02';
  end if;
  -- Queda después del que deshace, y un costo nunca queda tapado por uno deshecho.
  if datos ? 'vigente' or anterior.id is not null and anterior.unitario_sin_iva is null then
    hecho := greatest(hecho, anterior.registrado_en + interval '1 microsecond');
  end if;
  if quita then
    insert into public.costos (id, partida_id, registrado_en) values (clave, suya, hecho);
    return;
  end if;
  insert into public.proveedores (nombre) values (su_proveedor) on conflict do nothing;
  insert into public.costos (id, partida_id, proveedor_id, unitario_sin_iva, registrado_en)
    select clave, suya, p.id, (datos ->> 'unitario')::numeric, hecho
    from public.proveedores p where upper(btrim(p.nombre)) = su_proveedor;
end $$;

create or replace function guardar_estatus(clave uuid, datos jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  de_partida uuid;
  anterior record;
  -- Un celular con la hora adelantada taparía los cambios que sigan.
  hecho timestamptz := least((datos ->> 'fecha')::timestamptz, now());
begin
  if public.permiso() is null then
    raise exception 'No tienes permiso para cambiar el estatus' using errcode = '42501';
  end if;
  if datos ->> 'fecha' is null then raise exception 'Falta la fecha'; end if;
  if (datos ->> 'estatus' in ('En obra', 'Renovación', 'Pendiente de recolección', 'Ya recolectada')) is not true then
    raise exception 'Falta el estatus';
  end if;
  select pe.partida_id into de_partida
    from public.partidas_estado pe join public.folios f on f.id = pe.folio_id
    where f.folio = datos ->> 'folio' and pe.partida_id = (datos ->> 'partida')::uuid
      and pe.producto_id is not null and pe.descripcion like '%|%';
  if de_partida is null then raise exception 'No es un equipo en renta de este folio'; end if;
  perform from public.partidas where id = de_partida for update; -- Uno a la vez por equipo.
  if exists (select from public.maquinaria_estatus where id = clave) then return; end if;

  if datos ? 'vigente' then
    select id, registrado_en into anterior from public.maquinaria_estatus where partida_id = de_partida
      order by registrado_en desc nulls last, id limit 1;
    if anterior.id is distinct from (datos ->> 'vigente')::uuid then
      raise exception '%: el estatus cambió después. No se deshizo.', datos ->> 'folio' using errcode = 'SIC02';
    end if;
    hecho := greatest(hecho, anterior.registrado_en + interval '1 microsecond');
  end if;
  insert into public.maquinaria_estatus (id, partida_id, estatus, registrado_en)
    values (clave, de_partida, datos ->> 'estatus', hecho);
end $$;

-- Lo que se canceló junto lleva la misma clave, para reactivarlo junto.
alter table cancelaciones add column clave uuid;
create index on cancelaciones (clave);

drop function cancelar(text, uuid[]); -- Queda la misma, con la clave.
create function cancelar(folio_pedido text, productos uuid[], clave uuid default null) returns void
language plpgsql security definer set search_path = '' as $$
#variable_conflict use_variable
declare de_folio uuid;
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para cancelar' using errcode = '42501';
  end if;
  select id into de_folio from public.folios where folio = folio_pedido for update; -- Uno a la vez por folio.
  if de_folio is null then raise exception 'No existe el folio'; end if;
  if not coalesce(productos <@ array(select partida_id from public.partidas_estado where folio_id = de_folio), false) then
    raise exception 'Un producto no es de este folio';
  end if;
  if exists (select from public.partidas_estado
      where folio_id = de_folio and partida_id = any (productos) and not pendiente and not con_cancelacion) then
    raise exception 'Un producto ya se entregó. Regresa y revisa qué falta.';
  end if;
  insert into public.cancelaciones (folio_id, partida_id, clave) -- Las piezas las pone completar_piezas().
    select folio_id, partida_id, clave from public.partidas_estado
    where folio_id = de_folio and partida_id = any (productos) and pendiente;
end $$;

-- Lo cancelado con esa clave vuelve a estar pendiente. Lo que se haya entregado mientras tanto ya no cuenta.
-- Repetir el envío no falla.
create function reactivar(folio_pedido text, clave_pedida uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare de_folio uuid;
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para reactivar' using errcode = '42501';
  end if;
  select id into de_folio from public.folios where folio = folio_pedido for update; -- Uno a la vez por folio.
  if not exists (select from public.cancelaciones where folio_id = de_folio and clave = clave_pedida) then
    raise exception 'No existe esa cancelación';
  end if;
  update public.cancelaciones set reactivada_en = now(), reactivada_por = auth.uid()
    where folio_id = de_folio and clave = clave_pedida and reactivada_en is null;
end $$;
revoke execute on function cancelar(text, uuid[], uuid), reactivar(text, uuid) from public, anon, authenticated;
grant execute on function cancelar(text, uuid[], uuid), reactivar(text, uuid) to authenticated;

-- Igual que antes, pero un costo deshecho ya no cuenta.
create or replace function datos_sin_senal(conocida text default null) returns jsonb
language plpgsql stable set search_path = '' as $$
declare datos jsonb; huella text;
begin
  -- Sin esto, un usuario desactivado recibiría todo vacío y parecería que no falta nada.
  if public.permiso() is null then
    raise exception 'No tienes permiso para ver entregas' using errcode = '42501';
  end if;
  datos := jsonb_build_object(
    'folios', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id', f.id, 'folio', f.folio, 'estatus', fe.estatus,
        'empresa', e.nombre, 'obra', o.nombre, 'contacto', c.nombre, 'telefono', c.telefono,
        'partidas', p.partidas, 'entregas', n.entregas
      ) order by f.numero desc), '[]')
      from public.folios f
      join public.folios_estado fe on fe.folio_id = f.id
      join public.versiones v on v.id = f.version_vigente_id
      join public.empresas e on e.id = v.empresa_id
      left join public.obras o on o.id = v.obra_id
      left join public.contactos c on c.id = v.contacto_id
      cross join lateral (
        select jsonb_agg(jsonb_build_object(
          'id', pe.partida_id, 'descripcion', pe.descripcion, 'pedido', pe.pedido,
          'entregado', pe.entregado, 'cancelado', pe.cancelado, 'falta', pe.falta,
          'pendiente', pe.pendiente,
          -- Solo si ya lo tiene: cuánto costó no hace falta en el celular.
          'con_costo', coalesce((select unitario_sin_iva is not null from public.costos
          where partida_id = pe.partida_id order by registrado_en desc nulls last, id limit 1), false),
          'con_entrega', pe.con_entrega,
          -- Lo que pide Control de maquinaria: el equipo en renta y su último estatus.
          'categoria', pr.categoria,
          'estatus', (select estatus from public.maquinaria_estatus m where m.partida_id = pe.partida_id
            order by registrado_en desc nulls last, id limit 1),
          'estatus_en', (select registrado_en from public.maquinaria_estatus m where m.partida_id = pe.partida_id
            order by registrado_en desc nulls last, id limit 1)
        ) order by pe.orden, pe.partida_id) as partidas
        from public.partidas_estado pe left join public.productos pr on pr.id = pe.producto_id
        where pe.folio_id = f.id
      ) p
      cross join lateral (
        select coalesce(jsonb_agg(jsonb_build_object(
          'id', en.id, 'fecha', en.entregada_en, 'recibe', en.recibe, 'telefono', en.telefono,
          'comentarios', en.comentarios,
          'comprobante', (select ruta from public.archivos where folio_id = f.id and entrega_id = en.id and tipo = 'comprobante'
            order by creado_en, id limit 1),
          'partidas', (select coalesce(jsonb_agg(jsonb_build_object('id', partida_id, 'cantidad', cantidad)
              order by partida_id), '[]')
            from public.entrega_partidas where entrega_id = en.id)
        ) order by en.entregada_en nulls first, en.recibida_en, en.id), '[]') as entregas
        from public.entregas en where en.folio_id = f.id
      ) n
      where fe.estatus in ('Pendiente', 'En parte', 'Entregado') and p.partidas is not null
    ),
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
    )
  );
  huella := md5(datos::text);
  if huella = conocida then return null; end if;
  return datos || jsonb_build_object('huella', huella);
end $$;
create or replace function folios_sin_senal(cuales uuid[]) returns jsonb
language sql stable set search_path = '' as $$
  select coalesce(jsonb_agg(case when fe.estatus = 'Cancelado' or p.partidas is null
    then jsonb_build_object('id', f.id, 'folio', f.folio)
    else jsonb_strip_nulls(jsonb_build_object(
      'id', f.id, 'folio', f.folio, 'estatus', fe.estatus,
      'empresa', e.nombre, 'obra', o.nombre, 'contacto', c.nombre, 'telefono', c.telefono,
      'partidas', p.partidas, 'entregas', n.entregas
    )) end order by f.numero desc), '[]')
  from public.folios f
  join public.folios_indice fe on fe.folio_id = f.id
  join public.versiones v on v.id = f.version_vigente_id
  join public.empresas e on e.id = v.empresa_id
  left join public.obras o on o.id = v.obra_id
  left join public.contactos c on c.id = v.contacto_id
  cross join lateral (
    select jsonb_agg(jsonb_build_object(
      'id', pe.partida_id, 'descripcion', pe.descripcion, 'pedido', pe.pedido,
      'entregado', pe.entregado, 'cancelado', pe.cancelado, 'falta', pe.falta,
      'pendiente', pe.pendiente,
      -- Solo si ya lo tiene: cuánto costó no hace falta en el celular.
      'con_costo', coalesce((select unitario_sin_iva is not null from public.costos
          where partida_id = pe.partida_id order by registrado_en desc nulls last, id limit 1), false),
      'con_entrega', pe.con_entrega,
      -- Lo que pide Control de maquinaria: el equipo en renta y su último estatus.
      'categoria', pr.categoria, 'estatus', m.estatus, 'estatus_en', m.registrado_en
    ) order by pe.orden, pe.partida_id) as partidas
    from public.partidas_estado pe left join public.productos pr on pr.id = pe.producto_id
    left join lateral (select estatus, registrado_en from public.maquinaria_estatus
      where partida_id = pe.partida_id order by registrado_en desc nulls last, id limit 1) m on true
    where pe.folio_id = f.id
  ) p
  cross join lateral (
    select coalesce(jsonb_agg(jsonb_build_object(
      'id', en.id, 'fecha', en.entregada_en, 'recibe', en.recibe, 'telefono', en.telefono,
      'comentarios', en.comentarios,
      'comprobante', (select ruta from public.archivos where folio_id = f.id and entrega_id = en.id and tipo = 'comprobante'
        order by creado_en, id limit 1),
      'partidas', (select coalesce(jsonb_agg(jsonb_build_object('id', partida_id, 'cantidad', cantidad)
          order by partida_id), '[]')
        from public.entrega_partidas where entrega_id = en.id)
    ) order by en.entregada_en nulls first, en.recibida_en, en.id), '[]') as entregas
    from public.entregas en where en.folio_id = f.id
  ) n
  where f.id = any (cuales)
$$;
