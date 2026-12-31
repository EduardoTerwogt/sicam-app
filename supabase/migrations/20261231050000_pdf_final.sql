-- El PDF final firmado (#23): el servidor lo crea solo cuando ya no falta entregar nada ni ningún precio.
-- La base se lo pide a la función cotizacion-pdf y repite cada pocos minutos hasta que quede.

create extension if not exists pg_net with schema extensions;

-- La cuenta de los totales, en un solo lugar para la cotización y el final.
create function calcular_totales(suma numeric, con_iva boolean, tipo text, valor numeric)
returns table (subtotal numeric, descuento numeric, iva numeric, total numeric)
language sql immutable set search_path = '' as $$
  select round(suma, 2), round(d.descuento, 2),
    case when con_iva then round((suma - d.descuento) * 0.16, 2) end,
    round((suma - d.descuento) * case when con_iva then 1.16 else 1 end, 2)
  from (select least(suma, case tipo when 'porcentaje' then suma * valor / 100
    when 'monto' then valor else 0 end) as descuento) d
$$;
create or replace view version_totales with (security_invoker = true) as
select vp.version_id, t.subtotal, t.descuento, t.iva, t.total
from version_precios vp
cross join lateral (
  select coalesce(sum(r.cantidad * pp.unitario), 0) as suma
  from version_partidas r join partida_precios pp using (version_id, partida_id)
  where r.version_id = vp.version_id
) s
cross join lateral calcular_totales(s.suma, vp.con_iva, vp.descuento_tipo, vp.descuento) t;

-- Dónde se guarda.
create function ruta_final(folio text) returns text
language sql immutable set search_path = '' as $$ select folio || '/final.pdf' $$;

-- Un renglón por folio al que se le pidió su final. Con la clave, y solo con ella, la función lo crea.
create table finales (
  folio_id uuid primary key references folios,
  clave uuid not null unique default gen_random_uuid(),
  servidor text not null,
  peticion bigint, -- La última, en net._http_response.
  intentos integer not null default 0,
  llamado_en timestamptz
);
alter table finales enable row level security;
create trigger sin_borrar before delete on finales for each statement execute function impedir();
create policy leer on finales for select to authenticated using ((select permiso()) = 'total');
grant select on finales to authenticated;
create unique index on archivos (folio_id) where tipo = 'final';

-- El precio de una partida en la versión vigente o, si ya no está ahí, en la última que la tuvo.
create function precio_de_partida(partida uuid) returns numeric
language sql stable set search_path = '' as $$
  select pp.unitario
  from public.version_partidas r
  join public.versiones v on v.id = r.version_id
  join public.folios f on f.id = v.folio_id
  left join public.partida_precios pp using (version_id, partida_id)
  where r.partida_id = partida
  order by v.id = f.version_vigente_id desc, v.numero desc limit 1
$$;

-- Hubo entrega, ya no falta nada, todo lo entregado tiene precio y aún no existe.
create function listo_para_final(de_folio uuid) returns boolean
language sql stable set search_path = '' as $$
  select coalesce(bool_or(con_entrega) and not bool_or(pendiente)
      and bool_and(not con_entrega or public.precio_de_partida(partida_id) is not null), false)
    and not exists (select from public.archivos where folio_id = de_folio and tipo = 'final')
  from public.partidas_estado where folio_id = de_folio
$$;

create function llamar_final(de_folio uuid) returns void
language sql set search_path = '' as $$
  update public.finales set intentos = intentos + 1, llamado_en = now(), peticion = net.http_post(
    url := servidor || '/functions/v1/cotizacion-pdf',
    body := jsonb_build_object('clave', clave),
    headers := '{"Content-Type": "application/json", "x-region": "us-east-1"}',
    timeout_milliseconds := 20000)
  where folio_id = de_folio
$$;

-- Al entregar, cancelar o poner precio. Sale hasta que todo quedó guardado.
create function pedir_final() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  -- La dirección de este servidor, de la sesión de quien guarda. Una carga directa, como la de los datos
  -- de hoy, no trae sesión y no crea finales.
  este text := substring(auth.jwt() ->> 'iss' from '^(https?://.+)/auth/v1$');
  de_folio uuid;
begin
  if este is null then return null; end if;
  for de_folio in select distinct p.folio_id from nuevas n join public.partidas p on p.id = n.partida_id loop
    -- Al cotizar se guardan precios uno por uno: sin entregas no hay nada que revisar.
    continue when not exists (select from public.entregas where folio_id = de_folio)
      or not public.listo_para_final(de_folio);
    insert into public.finales (folio_id, servidor) values (de_folio, este) on conflict do nothing;
    perform public.llamar_final(de_folio);
  end loop;
  return null;
end $$;
create trigger pedir_final after insert on entrega_partidas
  referencing new table as nuevas for each statement execute function pedir_final();
create trigger pedir_final after insert on cancelaciones
  referencing new table as nuevas for each statement execute function pedir_final();
create trigger pedir_final after insert on partida_precios
  referencing new table as nuevas for each statement execute function pedir_final();

-- Repite lo que no quedó, cada vez más espaciado hasta una hora, y anota por qué falló.
create function reintentar_finales() returns void
language plpgsql set search_path = '' as $$
declare f public.finales; motivo text;
begin
  for f in select * from public.finales
    where not exists (select from public.archivos a where a.folio_id = finales.folio_id and a.tipo = 'final')
      and llamado_en <= now() - least(intentos, 12) * interval '5 minutes'
      and public.listo_para_final(folio_id)
    for update skip locked
  loop
    motivo := coalesce((select coalesce(r.error_msg, r.status_code || ' ' || r.content)
      from net._http_response r where r.id = f.peticion), 'El servidor no contestó');
    update public.bitacora set error = motivo, intentos = f.intentos
      where folio_id = f.folio_id and operacion = 'pdf_final' and resuelto_en is null;
    if not found then
      insert into public.bitacora (folio_id, operacion, error, intentos)
        values (f.folio_id, 'pdf_final', motivo, f.intentos);
    end if;
    perform public.llamar_final(f.folio_id);
  end loop;
end $$;
select cron.schedule('reintentar-finales', '*/5 * * * *', 'select public.reintentar_finales()');

-- Lo que lleva el final: lo entregado, sin pasar de lo pedido si se registró dos veces, las notas y la última entrega.
create function datos_final(clave_pedida uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare datos jsonb;
begin
  select jsonb_build_object(
    'ruta', public.ruta_final(f.folio), 'guardado', false,
    'folio', f.folio, 'fecha', public.fecha_corta(v.creado_en),
    'empresa', e.nombre, 'obra', o.nombre,
    'contacto', c.nombre, 'correo', c.correo, 'telefono', c.telefono,
    'partidas', p.partidas,
    'subtotal', t.subtotal, 'otros', nullif(-t.descuento, 0), 'iva', t.iva, 'total', t.total,
    'entrega', (
      select jsonb_build_object('fecha', coalesce(public.fecha_corta(n.entregada_en), ''),
        'recibe', coalesce(n.recibe, ''), 'telefono', n.telefono, 'comentario', n.comentarios,
        'firma', (select jsonb_build_object('ruta', ruta) from public.archivos
          where entrega_id = n.id and tipo = 'firma' order by creado_en desc limit 1))
      from public.entregas n
      where n.folio_id = f.id and exists (select from public.entrega_partidas
        where entrega_id = n.id and cantidad is distinct from 0)
      order by n.entregada_en desc nulls last, n.recibida_en desc limit 1)
  ) into datos
  from public.finales q
  join public.folios f on f.id = q.folio_id
  join public.versiones v on v.id = f.version_vigente_id
  join public.version_precios vp on vp.version_id = v.id
  join public.empresas e on e.id = v.empresa_id
  left join public.obras o on o.id = v.obra_id
  left join public.contactos c on c.id = v.contacto_id
  cross join lateral (
    select coalesce(sum(r.cantidad * r.unitario), 0) as suma, jsonb_agg(jsonb_build_object(
      'descripcion', r.descripcion, 'cantidad', r.cantidad,
      'unitario', round(r.unitario, 2), 'importe', round(r.cantidad * r.unitario, 2)
    ) order by r.fuera, r.orden) as partidas
    from (
      select pe.pedido is not distinct from 0 as fuera, pe.orden, pe.descripcion,
        case when pe.pedido = 0 then pe.entregado
          when pe.pedido > 0 then least(pe.entregado, pe.pedido) end as cantidad,
        public.precio_de_partida(pe.partida_id) as unitario
      from public.partidas_estado pe where pe.folio_id = f.id and pe.con_entrega
      union all
      select false, r.orden, r.nota, null, null
      from public.version_partidas r where r.version_id = v.id and r.nota is not null
    ) r
  ) p
  cross join lateral public.calcular_totales(p.suma, vp.con_iva, vp.descuento_tipo, vp.descuento) t
  where q.clave = clave_pedida and public.listo_para_final(f.id);
  if datos is null then raise exception 'No hay un final por crear' using errcode = 'P0002'; end if;
  -- Sin firma solo si la entrega no la tuvo.
  if datos #> '{entrega,firma,ruta}' = 'null' then raise exception 'La firma ya solo está en Drive'; end if;
  return jsonb_set(datos, '{entrega,firma}', coalesce(datos #> '{entrega,firma,ruta}', 'null'));
end $$;

-- Anota el PDF ya guardado. Repetirlo no lo duplica.
create function anotar_final(clave_pedida uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare de_folio uuid; archivo text;
begin
  select f.id, ob.name into de_folio, archivo
  from public.finales q join public.folios f on f.id = q.folio_id
  join storage.objects ob on ob.bucket_id = 'archivos' and ob.name = public.ruta_final(f.folio)
  where q.clave = clave_pedida;
  if archivo is null then raise exception 'No se guardó el archivo'; end if;
  insert into public.archivos (folio_id, tipo, ruta) values (de_folio, 'final', archivo) on conflict do nothing;
  update public.bitacora set resuelto_en = now()
    where folio_id = de_folio and operacion = 'pdf_final' and resuelto_en is null;
end $$;

-- Los productos a los que les falta precio, para escribirlo (CIE-1).
create function precios_por_completar(folio_pedido text) returns table (id uuid, nombre text, cantidad numeric)
language plpgsql stable set search_path = '' as $$
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para ver precios' using errcode = '42501';
  end if;
  return query select p.partida_id, p.descripcion, p.pedido
    from public.folios f join public.partidas_estado p on p.folio_id = f.id
    where f.folio = folio_pedido and p.partida_id in (select public.partidas_sin_precio(f.id))
    order by p.orden;
end $$;

-- Todos los precios que llegan, o ninguno. Repetir el envío no cambia nada.
create function completar_precios(folio_pedido text, precios jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  de_folio uuid;
  de_version uuid;
  producto uuid;
  anterior numeric;
  nuevo record;
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para poner precios' using errcode = '42501';
  end if;
  select f.id, f.version_vigente_id into de_folio, de_version
    from public.folios f where f.folio = folio_pedido for update; -- Uno a la vez por folio.
  if de_folio is null then raise exception 'No existe el folio'; end if;

  for nuevo in select * from jsonb_to_recordset(precios) x (id uuid, unitario numeric) loop
    if nuevo.unitario is null then raise exception 'Falta un precio'; end if;
    select r.producto_id, pp.unitario into producto, anterior
      from public.version_partidas r left join public.partida_precios pp using (version_id, partida_id)
      where r.version_id = de_version and r.partida_id = nuevo.id;
    if producto is null then raise exception 'Un producto no es de este folio'; end if;
    continue when anterior = nuevo.unitario;
    if anterior is not null then
      raise exception 'Un producto ya tiene otro precio' using errcode = 'SIC01';
    end if;
    insert into public.partida_precios (version_id, partida_id, unitario)
      values (de_version, nuevo.id, nuevo.unitario);

    -- Igual que al cotizar: un precio distinto actualiza el catálogo, y cero es un regalo.
    insert into public.precios_producto (producto_id, unitario, creado_en)
      select producto, nuevo.unitario, clock_timestamp()
      where nuevo.unitario > 0 and nuevo.unitario is distinct from (select unitario
        from public.precios_producto where producto_id = producto order by creado_en desc limit 1);
  end loop;
end $$;

revoke execute on function ruta_final(text), calcular_totales(numeric, boolean, text, numeric), precio_de_partida(uuid),
  listo_para_final(uuid), llamar_final(uuid), pedir_final(), reintentar_finales(), datos_final(uuid),
  anotar_final(uuid), precios_por_completar(text), completar_precios(text, jsonb)
  from public, anon, authenticated, service_role;
grant execute on function calcular_totales(numeric, boolean, text, numeric), precios_por_completar(text),
  completar_precios(text, jsonb) to authenticated;
grant execute on function datos_final(uuid), anotar_final(uuid) to service_role;
