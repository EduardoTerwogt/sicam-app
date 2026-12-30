-- PDF de la cotización (#12): lo crea la función cotizacion-pdf con el permiso de quien lo pide.
-- Se crea una vez por versión y se guarda, porque los datos del cliente pueden cambiar después.

insert into storage.buckets (id, name) values ('archivos', 'archivos');

-- Nadie cambia ni borra un archivo. Cada ticket que guarda otro tipo agrega su permiso.
create policy leer_archivos on storage.objects for select to authenticated
  using (bucket_id = 'archivos' and (select public.permiso()) = 'total');
create policy guardar_cotizacion on storage.objects for insert to authenticated
  with check (bucket_id = 'archivos' and (select public.permiso()) = 'total'
    and name ~ '^SIC\d+/cotizacion-v\d+\.pdf$');

create unique index on archivos (version_id) where tipo = 'cotizacion';

-- Lo que lleva el PDF de la versión vigente. Los totales siguen a lib/cotizador/calculos.dart.
create function datos_cotizacion(folio_pedido text) returns jsonb
language plpgsql stable set search_path = '' as $$
declare datos jsonb;
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para ver cotizaciones' using errcode = '42501';
  end if;
  select jsonb_build_object(
    'ruta', f.folio || '/cotizacion-v' || v.numero || '.pdf',
    'guardado', exists (select from public.archivos where version_id = v.id and tipo = 'cotizacion'),
    'folio', f.folio,
    'fecha', to_char(dia, 'DD-') || (array['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago',
      'sep', 'oct', 'nov', 'dic'])[extract(month from dia)] || to_char(dia, '-YYYY'),
    'empresa', e.nombre, 'obra', o.nombre,
    'contacto', c.nombre, 'correo', c.correo, 'telefono', c.telefono,
    'partidas', p.partidas,
    'subtotal', round(p.subtotal, 2),
    'otros', nullif(-round(d.descuento, 2), 0),
    'iva', case when vp.con_iva then round((p.subtotal - d.descuento) * 0.16, 2) end,
    'total', round((p.subtotal - d.descuento) * case when vp.con_iva then 1.16 else 1 end, 2)
  ) into datos
  from public.folios f
  join public.versiones v on v.id = f.version_vigente_id
  join public.version_precios vp on vp.version_id = v.id
  join public.empresas e on e.id = v.empresa_id
  left join public.obras o on o.id = v.obra_id
  left join public.contactos c on c.id = v.contacto_id
  cross join lateral (select v.creado_en at time zone 'America/Mexico_City' as dia) fecha
  cross join lateral (
    select coalesce(sum(r.cantidad * pp.unitario), 0) as subtotal,
      jsonb_agg(jsonb_build_object(
        'descripcion', coalesce(pr.descripcion, r.nota), 'cantidad', r.cantidad,
        'unitario', round(pp.unitario, 2), 'importe', round(r.cantidad * pp.unitario, 2)
      ) order by r.orden) as partidas
    from public.version_partidas r
    left join public.productos pr on pr.id = r.producto_id
    left join public.partida_precios pp using (version_id, partida_id)
    where r.version_id = v.id
  ) p
  cross join lateral (select least(p.subtotal, case vp.descuento_tipo
    when 'porcentaje' then p.subtotal * vp.descuento / 100
    when 'monto' then vp.descuento else 0 end) as descuento) d
  where f.folio = folio_pedido;
  if datos is null then raise exception 'No existe el folio %', folio_pedido using errcode = 'P0002'; end if;
  return datos;
end $$;

-- Anota el PDF ya guardado. Repetirlo no lo duplica.
create function anotar_cotizacion(ruta_guardada text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para guardar cotizaciones' using errcode = '42501';
  end if;
  insert into public.archivos (folio_id, version_id, tipo, ruta)
  select f.id, v.id, 'cotizacion', ob.name
  from storage.objects ob
  join public.folios f on f.folio = split_part(ob.name, '/', 1)
  join public.versiones v on v.folio_id = f.id
  where ob.bucket_id = 'archivos' and ob.name = ruta_guardada
    and ob.name = f.folio || '/cotizacion-v' || v.numero || '.pdf'
  on conflict do nothing;
  if not exists (select from public.archivos where ruta = ruta_guardada) then
    raise exception 'No se guardó el archivo %', ruta_guardada;
  end if;
end $$;

revoke execute on function datos_cotizacion(text), anotar_cotizacion(text) from public, anon, authenticated;
grant execute on function datos_cotizacion(text), anotar_cotizacion(text) to authenticated;
