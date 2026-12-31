-- Registrar costos (#24).

-- "clave" la crea el celular una vez por costo: reenviarla no lo duplica. Corregir uno es
-- agregar otro: vale el más reciente.
create function guardar_costo(clave uuid, datos jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  suya uuid := (datos ->> 'partida')::uuid;
  su_proveedor text := public.nombre_limpio(datos ->> 'proveedor');
begin
  if public.permiso() is null then
    raise exception 'No tienes permiso para registrar costos' using errcode = '42501';
  end if;
  if not exists (select from public.version_partidas v join public.folios f on f.id = v.folio_id
      where f.folio = datos ->> 'folio' and v.partida_id = suya and v.producto_id is not null) then
    raise exception 'El producto no es de este folio';
  end if;
  if (jsonb_typeof(datos -> 'unitario') = 'number' and (datos ->> 'unitario')::numeric > 0) is not true then
    raise exception 'Falta el costo';
  end if;
  if su_proveedor is null then raise exception 'Falta el proveedor'; end if;
  if datos ->> 'fecha' is null then raise exception 'Falta la fecha'; end if;

  insert into public.proveedores (nombre) values (su_proveedor) on conflict do nothing;
  insert into public.costos (id, partida_id, proveedor_id, unitario_sin_iva, registrado_en)
    select clave, suya, p.id, (datos ->> 'unitario')::numeric, (datos ->> 'fecha')::timestamptz
    from public.proveedores p where upper(btrim(p.nombre)) = su_proveedor
    on conflict (id) do nothing;
end $$;
revoke execute on function guardar_costo(uuid, jsonb) from public, anon, authenticated;
grant execute on function guardar_costo(uuid, jsonb) to authenticated;

-- Igual que antes, más 'con_costo'.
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
          'con_costo', exists (select from public.costos where partida_id = pe.partida_id),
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
