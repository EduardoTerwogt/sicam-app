-- Consultar folios (#14). Llevan precios: solo para acceso total.

create function mes(momento timestamptz) returns text
language sql stable set search_path = '' as $$
  select (array['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre',
    'octubre', 'noviembre', 'diciembre'])[extract(month from momento at time zone 'America/Mexico_City')]
$$;

-- "28-dic-2026", el día de México.
create function fecha_corta(momento timestamptz) returns text
language sql stable set search_path = '' as $$
  select to_char(dia, 'DD-') || left(public.mes(momento), 3) || to_char(dia, '-YYYY')
  from (select momento at time zone 'America/Mexico_City' as dia) x
$$;

-- Los productos sin precio de la versión vigente de un folio, salvo los cancelados.
create function partidas_sin_precio(de_folio uuid) returns setof uuid
language sql stable set search_path = '' as $$
  select p.partida_id
  from public.partidas_estado p join public.folios f on f.id = p.folio_id
  where f.id = de_folio and public.permiso() = 'total'
    and p.pedido is distinct from 0 and (p.pendiente or p.con_entrega)
    and not exists (select from public.partida_precios pp
      where pp.version_id = f.version_vigente_id and pp.partida_id = p.partida_id)
$$;

-- Busca por folio, empresa, obra o fecha, escrita "28 dic", "28/12/2026" o "diciembre 2026".
-- Sin texto, los más nuevos. La fecha de un folio es la de su versión 1.
create function buscar_folios(texto text, solo text[] default null, cuantos integer default 100)
returns table (folio text, fecha text, empresa text, obra text, estatus text, falta_precio boolean, total numeric)
language plpgsql stable set search_path = '' as $$
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para ver folios' using errcode = '42501';
  end if;
  return query
  with busqueda as materialized (
    select buscadas, substring(upper(texto) from '^\s*(?:SIC)?[\s-]*0*([0-9]+)\s*$') as exacto
    from public.palabras(texto) buscadas
    where buscadas <> '{}' or btrim(texto) = '' -- Un signo suelto no trae todo.
  ), elegidos as materialized (
    select f.id, f.folio, f.version_vigente_id, v1.creado_en, e.nombre as empresa, o.nombre as obra, s.estatus,
      row_number() over (order by f.numero::text is not distinct from exacto desc, d.valor, f.numero desc) as lugar
    from busqueda
    cross join public.folios f
    join public.folios_estado s on s.folio_id = f.id
    join public.versiones v on v.id = f.version_vigente_id
    join public.versiones v1 on v1.folio_id = f.id and v1.numero = 1
    join public.empresas e on e.id = v.empresa_id
    left join public.obras o on o.id = v.obra_id
    cross join lateral (select v1.creado_en at time zone 'America/Mexico_City' as dia) x
    cross join lateral (select public.diferencia(buscadas, concat_ws(' ', f.folio, f.numero,
      to_char(dia, 'FMDD DD MM YYYY FMDD/FMMM/YYYY DD/MM/YYYY DD/MM/YY'), public.mes(v1.creado_en),
      e.nombre, o.nombre)) as valor offset 0) d
    where (solo is null or s.estatus = any (solo))
      and d.valor < 10 -- Cada palabra sin parecido suma 10: aquí deben estar todas.
    order by lugar limit cuantos
  )
  select x.folio, public.fecha_corta(x.creado_en), x.empresa, x.obra, x.estatus,
    -- Igual que en Avisos: importa cuando ya hubo entrega.
    x.estatus in ('En parte', 'Entregado') and exists (select from public.partidas_sin_precio(x.id)),
    t.total
  from elegidos x join public.version_totales t on t.version_id = x.version_vigente_id
  order by x.lugar;
end $$;

-- Todo lo de un folio. Cada versión va como la captura la app (Cotizacion.aJson).
create function consultar_folio(folio_pedido text) returns jsonb
language plpgsql stable set search_path = '' as $$
declare datos jsonb;
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para ver folios' using errcode = '42501';
  end if;
  select jsonb_build_object(
    'folio', f.folio,
    'estatus', (select estatus from public.folios_estado where folio_id = f.id),
    'productos', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'nombre', p.descripcion, 'pedido', p.pedido, 'entregado', p.entregado, 'cancelado', p.cancelado,
        'estatus', case when p.pendiente and p.con_entrega then 'En parte' when p.pendiente then 'Pendiente'
          when p.con_entrega then 'Entregado' else 'Cancelado' end,
        'falta_precio', p.partida_id in (select public.partidas_sin_precio(f.id))
      ) order by p.pedido is not distinct from 0, p.orden), '[]')
      from public.partidas_estado p where p.folio_id = f.id),
    'versiones', (
      select jsonb_agg(jsonb_build_object(
        'clave', v.id, 'numero', v.numero, 'fecha', public.fecha_corta(v.creado_en),
        'vigente', v.id = f.version_vigente_id,
        'empresa', jsonb_build_object('id', e.id, 'nombre', e.nombre),
        'obra', case when o.id is not null then jsonb_build_object('id', o.id, 'nombre', o.nombre) end,
        'contacto', jsonb_build_object('id', c.id, 'nombre', coalesce(c.nombre, ''),
          'telefono', coalesce(c.telefono, ''), 'correo', coalesce(c.correo, '')),
        'con_iva', vp.con_iva, 'descuento_tipo', vp.descuento_tipo, 'descuento', vp.descuento,
        'partidas', (
          select coalesce(jsonb_agg(jsonb_build_object(
            'producto_id', r.producto_id, 'nombre', pr.descripcion, 'nota', r.nota, 'cantidad', r.cantidad,
            'unitario', pp.unitario,
            'costo', (select unitario_sin_iva from public.costos where partida_id = r.partida_id
              order by registrado_en desc nulls last limit 1)
          ) order by r.orden), '[]')
          from public.version_partidas r
          left join public.productos pr on pr.id = r.producto_id
          left join public.partida_precios pp using (version_id, partida_id)
          where r.version_id = v.id)
      ) order by v.numero desc)
      from public.versiones v
      join public.version_precios vp on vp.version_id = v.id
      join public.empresas e on e.id = v.empresa_id
      left join public.obras o on o.id = v.obra_id
      left join public.contactos c on c.id = v.contacto_id
      where v.folio_id = f.id),
    'entregas', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id', n.id, 'fecha', public.fecha_corta(n.entregada_en),
        'hora', to_char(n.entregada_en at time zone 'America/Mexico_City', 'HH24:MI'),
        'recibe', n.recibe, 'telefono', n.telefono, 'comentarios', n.comentarios,
        'productos', (
          select coalesce(jsonb_agg(jsonb_build_object('nombre', p.descripcion, 'cantidad', ep.cantidad)
            order by p.orden), '[]')
          from public.entrega_partidas ep join public.partidas_estado p using (partida_id)
          where ep.entrega_id = n.id)
      ) order by n.entregada_en nulls first, n.recibida_en), '[]')
      from public.entregas n where n.folio_id = f.id),
    -- La firma y las fotos ya van dentro del comprobante.
    'archivos', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'tipo', a.tipo, 'ruta', a.ruta, 'fecha', public.fecha_corta(a.creado_en),
        'version', v.numero, 'entrega', a.entrega_id
      ) order by a.creado_en), '[]')
      from public.archivos a left join public.versiones v on v.id = a.version_id
      where a.folio_id = f.id and a.tipo in ('cotizacion', 'comprobante', 'final'))
  ) into datos
  from public.folios f where f.folio = folio_pedido;
  if datos is null then raise exception 'No existe el folio %', folio_pedido using errcode = 'P0002'; end if;
  return datos;
end $$;

grant execute on function mes(timestamptz), fecha_corta(timestamptz), partidas_sin_precio(uuid),
  buscar_folios(text, text[], integer), consultar_folio(text) to authenticated;
