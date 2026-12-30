-- Lo que el celular guarda para trabajar sin señal (#18): folios con algo pendiente o entregado
-- y proveedores. Se lee con el permiso de quien pregunta y no lleva precios.
-- "conocida" es la huella de lo que el celular ya tiene: si nada cambió, regresa nulo. Por eso
-- cada lista lleva un orden fijo.
create function datos_sin_senal(conocida text default null) returns jsonb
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
    )
  );
  huella := md5(datos::text);
  if huella = conocida then return null; end if;
  return datos || jsonb_build_object('huella', huella);
end $$;
grant execute on function datos_sin_senal(text) to authenticated;
