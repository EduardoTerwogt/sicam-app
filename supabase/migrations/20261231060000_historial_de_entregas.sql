-- El historial de entregas (#22): el operador vuelve a abrir los comprobantes, y nada más.

-- Ve el archivo quien puede ver su renglón en "archivos". El PDF final lleva precios: es de otro tipo.
create policy leer_comprobantes on storage.objects for select to authenticated
  using (bucket_id = 'archivos' and exists (select from public.archivos a
    where a.ruta = objects.name and a.tipo = 'comprobante'));
create index on archivos (ruta);

-- Igual que antes, más "con_entrega" y "estatus_en" en cada producto y "comprobante", dónde está el de cada entrega. Van en el
-- orden de consultar_folio: el número de cada comprobante es el mismo en ambos lados.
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
          'pendiente', pe.pendiente, 'con_entrega', pe.con_entrega,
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
