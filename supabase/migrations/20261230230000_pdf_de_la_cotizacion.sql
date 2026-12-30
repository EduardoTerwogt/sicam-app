-- PDF de la cotización (#12): lo crea la función cotizacion-pdf con el permiso de quien lo pide.
-- Se crea una vez por versión y se guarda, porque los datos del cliente pueden cambiar después.

insert into storage.buckets (id, name, allowed_mime_types)
  values ('archivos', 'archivos', array['application/pdf']);

-- Dónde se guarda el PDF.
create function ruta_cotizacion(folio text, version integer) returns text
language sql immutable set search_path = '' as $$
  select folio || '/cotizacion-v' || version || '.pdf'
$$;

-- Nadie cambia ni borra un archivo. Cada ticket que guarda otro tipo agrega su permiso.
create policy leer_archivos on storage.objects for select to authenticated
  using (bucket_id = 'archivos' and (select public.permiso()) = 'total');
create policy guardar_cotizacion on storage.objects for insert to authenticated
  with check (bucket_id = 'archivos' and (select public.permiso()) = 'total'
    and exists (select from public.folios f join public.versiones v on v.folio_id = f.id
      where f.folio = split_part(objects.name, '/', 1)
        and public.ruta_cotizacion(f.folio, v.numero) = objects.name));

create unique index on archivos (version_id) where tipo = 'cotizacion';

-- Los mismos totales que lib/cotizador/calculos.dart. "iva" vacío es que no se cobra.
create view version_totales with (security_invoker = true) as
select vp.version_id, round(s.subtotal, 2) as subtotal, round(d.descuento, 2) as descuento,
  case when vp.con_iva then round((s.subtotal - d.descuento) * 0.16, 2) end as iva,
  round((s.subtotal - d.descuento) * case when vp.con_iva then 1.16 else 1 end, 2) as total
from version_precios vp
cross join lateral (
  select coalesce(sum(r.cantidad * pp.unitario), 0) as subtotal
  from version_partidas r join partida_precios pp using (version_id, partida_id)
  where r.version_id = vp.version_id
) s
cross join lateral (select least(s.subtotal, case vp.descuento_tipo
  when 'porcentaje' then s.subtotal * vp.descuento / 100
  when 'monto' then vp.descuento else 0 end) as descuento) d;
grant select on version_totales to authenticated;

-- Lo que lleva el PDF de la versión vigente.
create function datos_cotizacion(folio_pedido text) returns jsonb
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
  join public.versiones v on v.id = f.version_vigente_id
  join public.version_totales t on t.version_id = v.id
  join public.empresas e on e.id = v.empresa_id
  left join public.obras o on o.id = v.obra_id
  left join public.contactos c on c.id = v.contacto_id
  cross join lateral (select v.creado_en at time zone 'America/Mexico_City' as dia) fecha
  cross join lateral (
    select jsonb_agg(jsonb_build_object(
      'descripcion', coalesce(pr.descripcion, r.nota), 'cantidad', r.cantidad,
      'unitario', round(pp.unitario, 2), 'importe', round(r.cantidad * pp.unitario, 2)
    ) order by r.orden) as partidas
    from public.version_partidas r
    left join public.productos pr on pr.id = r.producto_id
    left join public.partida_precios pp using (version_id, partida_id)
    where r.version_id = v.id
  ) p
  where f.folio = folio_pedido;
  if datos is null then raise exception 'No existe el folio %', folio_pedido using errcode = 'P0002'; end if;
  return datos;
end $$;

-- Anota el PDF ya guardado. Repetirlo no lo duplica.
create function anotar_cotizacion(ruta_guardada text) returns void
language plpgsql security definer set search_path = '' as $$
declare de_folio uuid; de_version uuid;
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para guardar cotizaciones' using errcode = '42501';
  end if;
  select f.id, v.id into de_folio, de_version
  from storage.objects ob
  join public.folios f on f.folio = split_part(ob.name, '/', 1)
  join public.versiones v on v.folio_id = f.id and ob.name = public.ruta_cotizacion(f.folio, v.numero)
  where ob.bucket_id = 'archivos' and ob.name = ruta_guardada;
  if de_version is null then raise exception 'No se guardó el archivo %', ruta_guardada; end if;
  insert into public.archivos (folio_id, version_id, tipo, ruta)
    values (de_folio, de_version, 'cotizacion', ruta_guardada) on conflict do nothing;
end $$;

revoke execute on function ruta_cotizacion(text, integer), datos_cotizacion(text),
  anotar_cotizacion(text) from public, anon, authenticated;
grant execute on function ruta_cotizacion(text, integer), datos_cotizacion(text),
  anotar_cotizacion(text) to authenticated;
