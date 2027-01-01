-- Cancelar piezas: el total se ajusta sin otra versión ni otro PDF, y se reactiva cuando haga falta (#15).

-- Ya sin lo cancelado en esa versión.
create or replace view version_totales with (security_invoker = true) as
select vp.version_id, t.subtotal, t.descuento, t.iva, t.total
from version_precios vp
cross join lateral (
  select coalesce(sum((r.cantidad - coalesce(c.piezas, 0)) * pp.unitario), 0) as suma
  from version_partidas r join partida_precios pp using (version_id, partida_id)
  left join lateral (
    select sum(cantidad) as piezas from cancelaciones
    where partida_id = r.partida_id and version_id = r.version_id and reactivada_en is null
  ) c on true
  where r.version_id = vp.version_id
) s
cross join lateral calcular_totales(s.suma, vp.con_iva, vp.descuento_tipo, vp.descuento) t;

-- Igual que antes: el PDF es el de lo que se cotizó, con sus propios totales.
create or replace function datos_cotizacion(folio_pedido text, version_pedida integer default null) returns jsonb
language plpgsql stable set search_path = '' as $$
declare datos jsonb;
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para ver cotizaciones' using errcode = '42501';
  end if;
  select jsonb_build_object(
    'ruta', public.ruta_cotizacion(f.folio, v.numero),
    'guardado', exists (select from public.archivos where version_id = v.id and tipo = 'cotizacion'),
    'folio', f.folio,
    'fecha', to_char(dia, 'DD-') || (array['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago',
      'sep', 'oct', 'nov', 'dic'])[extract(month from dia)] || to_char(dia, '-YYYY'),
    'empresa', e.nombre, 'obra', o.nombre,
    'contacto', c.nombre, 'correo', c.correo, 'telefono', c.telefono,
    'partidas', p.partidas,
    'subtotal', t.subtotal, 'otros', nullif(-t.descuento, 0), 'iva', t.iva, 'total', t.total
  ) into datos
  from public.folios f
  join public.versiones v on v.folio_id = f.id
    and case when version_pedida is null then v.id = f.version_vigente_id else v.numero = version_pedida end
  join public.version_precios vp on vp.version_id = v.id
  join public.empresas e on e.id = v.empresa_id
  left join public.obras o on o.id = v.obra_id
  left join public.contactos c on c.id = v.contacto_id
  cross join lateral (select v.creado_en at time zone 'America/Mexico_City' as dia) fecha
  cross join lateral (
    select jsonb_agg(jsonb_build_object(
      'descripcion', coalesce(pr.descripcion, r.nota), 'cantidad', r.cantidad,
      'unitario', round(pp.unitario, 2), 'importe', round(r.cantidad * pp.unitario, 2)
    ) order by r.orden) as partidas, coalesce(sum(r.cantidad * pp.unitario), 0) as suma
    from public.version_partidas r
    left join public.productos pr on pr.id = r.producto_id
    left join public.partida_precios pp using (version_id, partida_id)
    where r.version_id = v.id
  ) p
  cross join lateral public.calcular_totales(p.suma, vp.con_iva, vp.descuento_tipo, vp.descuento) t
  where f.folio = folio_pedido;
  if datos is null then raise exception 'No existe el folio %', folio_pedido using errcode = 'P0002'; end if;
  return datos;
end $$;

-- Igual que antes, y también al usar otra versión: lo que se entregó mientras tanto ya no está cancelado ahí.
create or replace function descontar_cancelado() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.cancelaciones c set cantidad = n.piezas
  from (
    select ca.id, greatest(least(ca.cantidad, pe.cancelado - coalesce(sum(ca.cantidad) over (
      partition by ca.partida_id
      order by ca.creado_en, ca.id rows between unbounded preceding and 1 preceding), 0)), 0) as piezas
    from public.cancelaciones ca join public.partidas_estado pe using (partida_id)
    join public.folios f on f.id = ca.folio_id and f.version_vigente_id = ca.version_id
    where ca.reactivada_en is null and pe.pedido > 0
      and case tg_table_name when 'folios' then ca.folio_id = (to_jsonb(new) ->> 'id')::uuid
        else ca.partida_id = (to_jsonb(new) ->> 'partida_id')::uuid end
  ) n where c.id = n.id and c.cantidad > n.piezas;
  return null;
end $$;
create trigger descontar_cancelado after update of version_vigente_id on folios
  for each row when (old.version_vigente_id is distinct from new.version_vigente_id)
  execute function descontar_cancelado();

-- Con piezas: [{"partida", "cantidad"}], sin cantidad si se pidió sin ella. "clave" la crea la app una vez:
-- repetirla no cancela de más.
drop function cancelar(text, uuid[], uuid);
create function cancelar(folio_pedido text, piezas jsonb, clave uuid) returns void
language plpgsql security definer set search_path = '' as $$
#variable_conflict use_variable
declare de_folio uuid;
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para cancelar' using errcode = '42501';
  end if;
  select id into de_folio from public.folios where folio = folio_pedido for update; -- Uno a la vez por folio.
  if de_folio is null then raise exception 'No existe el folio'; end if;
  if clave is null or jsonb_path_exists(piezas, '$[*]') is not true then raise exception 'Elige qué cancelar'; end if;
  if exists (select from public.cancelaciones c
      where c.folio_id = de_folio and c.clave = clave and c.reactivada_en is null) then return; end if;
  if exists (select from public.cancelaciones c where c.folio_id = de_folio and c.clave = clave) then
    raise exception 'Alguien ya reactivó esas piezas. Revisa qué cancelar.';
  end if;

  if exists (select from jsonb_array_elements(piezas) x where not exists (select from public.partidas_estado p
      where p.folio_id = de_folio and p.partida_id = (x ->> 'partida')::uuid)) then
    raise exception 'Un producto no es de este folio';
  end if;
  if exists (
    select from (
      select (x ->> 'partida')::uuid as partida, sum((x ->> 'cantidad')::numeric) as cuantas, min((x ->> 'cantidad')::numeric) as menos
      from jsonb_array_elements(piezas) x group by 1
    ) x join public.partidas_estado p on p.partida_id = x.partida
    where not p.pendiente or (x.cuantas is null) <> (p.falta is null) or x.menos <= 0 or x.cuantas > p.falta
  ) then
    raise exception 'Lo que falta entregar ya cambió. Revisa qué cancelar.';
  end if;
  insert into public.cancelaciones (folio_id, partida_id, cantidad, clave)
    select de_folio, (x ->> 'partida')::uuid, sum((x ->> 'cantidad')::numeric), clave
    from jsonb_array_elements(piezas) x group by 2;
end $$;

-- Regresa a pendiente lo de esas cancelaciones; repetirlo no cambia nada. Las de antes no tenían clave: vale
-- su id. Lo de otra versión ya no está en juego: reactivarlo no regresaría nada.
drop function reactivar(text, uuid);
create function reactivar(folio_pedido text, claves uuid[]) returns void
language plpgsql security definer set search_path = '' as $$
declare f public.folios;
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para reactivar' using errcode = '42501';
  end if;
  select * into f from public.folios where folio = folio_pedido for update; -- Uno a la vez por folio.
  if not exists (select from public.cancelaciones where folio_id = f.id and coalesce(clave, id) = any (claves)) then
    raise exception 'No existe esa cancelación';
  end if;
  if exists (select from public.cancelaciones
      where folio_id = f.id and coalesce(clave, id) = any (claves) and version_id <> f.version_vigente_id) then
    raise exception 'Se canceló en otra versión de %. Modifica el folio para regresar los productos.', folio_pedido;
  end if;
  update public.cancelaciones set reactivada_en = now(), reactivada_por = auth.uid()
    where folio_id = f.id and coalesce(clave, id) = any (claves) and reactivada_en is null;
end $$;

-- Igual que antes, más lo que se puede cancelar y lo ya cancelado, con quién y cuándo.
create or replace function abrir_folio(folio_pedido text) returns jsonb
language sql stable set search_path = '' as $$
  select public.consultar_folio(folio_pedido) || (select jsonb_build_object(
    'final', case when exists (select from public.finales q where q.folio_id = f.id and q.hecho is null) then
      case when exists (select from public.bitacora b
          where b.folio_id = f.id and b.operacion = 'pdf_final' and b.resuelto_en is null)
        then 'fallo' else 'creando' end end,
    'pendientes', (
      select coalesce(jsonb_agg(jsonb_build_object('partida', p.partida_id, 'nombre', p.descripcion,
        'falta', p.falta, 'unitario', pp.unitario) order by p.orden), '[]')
      from public.partidas_estado p
      left join public.partida_precios pp on pp.partida_id = p.partida_id and pp.version_id = f.version_vigente_id
      where p.folio_id = f.id and p.pendiente),
    'cancelaciones', (
      select coalesce(jsonb_agg(jsonb_build_object('clave', x.clave, 'quien', x.quien,
        'fecha', public.fecha_corta(x.cuando), 'productos', x.productos) order by x.cuando desc), '[]')
      from (
        select coalesce(c.clave, c.id) as clave, min(c.creado_en) as cuando, min(u.nombre) as quien,
          jsonb_agg(jsonb_build_object('partida', c.partida_id, 'nombre', pr.descripcion, 'cantidad', c.cantidad)
            order by r.orden) as productos
        from public.cancelaciones c
        join public.version_partidas r on r.version_id = c.version_id and r.partida_id = c.partida_id
        join public.productos pr on pr.id = r.producto_id
        left join public.usuarios u on u.id = c.creado_por
        where c.folio_id = f.id and c.version_id = f.version_vigente_id and c.reactivada_en is null
          and c.cantidad is distinct from 0 -- Una entrega tardía se la llevó.
        group by 1
      ) x))
  from public.folios f where f.folio = folio_pedido)
$$;

revoke execute on function cancelar(text, jsonb, uuid), reactivar(text, uuid[]) from public, anon, authenticated;
grant execute on function cancelar(text, jsonb, uuid), reactivar(text, uuid[]) to authenticated;
