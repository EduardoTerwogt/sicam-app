-- Avisar si dos personas entregan lo mismo (#20). Las dos entregas se guardan: ya ocurrieron.

-- Un aviso por entrega, para el operador y para acceso total: cada uno atiende el suyo.
create function avisar_repetida() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.avisos (folio_id, para, tipo, detalle)
  select r.folio_id, para, 'entrega_repetida', r.detalle
  from (
    select n.folio_id, string_agg(concat_ws(' ',
      -- Solo lo que sobra. Sin cantidad se entregó completo otra vez.
      trim_scale(nullif(least(n.cantidad, pe.entregado - pe.pedido), 0)), pe.descripcion), ', ' order by pe.orden) as detalle
    from nuevas n join public.partidas_estado pe using (partida_id)
    where pe.entregado > pe.pedido or n.cantidad = 0
      or (n.cantidad is null and exists (select from public.entrega_partidas a
        where a.partida_id = n.partida_id and a.entrega_id <> n.entrega_id))
    group by n.folio_id, n.entrega_id
  ) r cross join unnest(array['total', 'operador']) para;
  return null;
end $$;
revoke execute on function avisar_repetida() from public, anon, authenticated;
create trigger avisar_repetida after insert on entrega_partidas
  referencing new table as nuevas for each statement execute function avisar_repetida();

create function atender_aviso(aviso uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if public.permiso() is null then
    raise exception 'No tienes permiso para atender avisos' using errcode = '42501';
  end if;
  update public.avisos set atendido_en = now()
    where id = aviso and para = public.permiso() and atendido_en is null;
end $$;
revoke execute on function atender_aviso(uuid) from public, anon, authenticated;
grant execute on function atender_aviso(uuid) to authenticated;

-- Igual que antes, más 'avisos'.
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
          -- Lo que pide Control de maquinaria: el equipo en renta y su último estatus.
          'categoria', pr.categoria,
          'estatus', (select estatus from public.maquinaria_estatus m where m.partida_id = pe.partida_id
            order by registrado_en desc nulls last, id limit 1)
        ) order by pe.orden, pe.partida_id) as partidas
        from public.partidas_estado pe left join public.productos pr on pr.id = pe.producto_id
        where pe.folio_id = f.id
      ) p
      cross join lateral (
        select coalesce(jsonb_agg(jsonb_build_object(
          'id', en.id, 'fecha', en.entregada_en, 'recibe', en.recibe, 'telefono', en.telefono,
          'comentarios', en.comentarios,
          'partidas', (select coalesce(jsonb_agg(jsonb_build_object('id', partida_id, 'cantidad', cantidad)
              order by partida_id), '[]')
            from public.entrega_partidas where entrega_id = en.id)
        ) order by en.entregada_en, en.id), '[]') as entregas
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
