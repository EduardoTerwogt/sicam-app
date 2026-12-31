-- Rehacer el PDF final si después de creado llega una entrega que suma piezas, hecha sin señal (#78).
-- El nombre del archivo sale de lo que cobra: con otras piezas es otro archivo, y el anterior se conserva.

alter table finales add column hecho text; -- El último creado. Nulo si hay uno por crear.
drop index archivos_folio_id_idx1; -- Era un solo final por folio.
create unique index on archivos (ruta) where tipo = 'final';

-- Las mismas piezas que cobra datos_final(): una entrega repetida no las cambia. Si allá cambia la cuenta, aquí también.
create or replace function ruta_final(folio text) returns text
language sql stable set search_path = '' as $$
  select f.folio || '/final-' || left(md5(string_agg(p.partida_id || ':' || coalesce(trim_scale(
    case when p.pedido = 0 then p.entregado when p.pedido > 0 then least(p.entregado, p.pedido) end)::text, ''),
    ',' order by p.partida_id)), 8) || '.pdf'
  from public.folios f join public.partidas_estado p on p.folio_id = f.id
  where f.folio = $1 and p.con_entrega
  group by f.folio
$$;

-- Los que ya se habían creado no se repiten.
update finales q set hecho = ruta_final(f.folio) from folios f
  where f.id = q.folio_id and exists (select from archivos where folio_id = f.id and tipo = 'final');

-- Hubo entrega, ya no falta nada, todo lo entregado tiene precio y aún no existe el de estas piezas.
create or replace function listo_para_final(de_folio uuid) returns boolean
language sql stable set search_path = '' as $$
  select coalesce(bool_or(con_entrega) and not bool_or(pendiente)
      and bool_and(not con_entrega or public.precio_de_partida(partida_id) is not null), false)
    and not exists (select from public.finales q join public.folios f on f.id = q.folio_id
      where q.folio_id = de_folio and q.hecho = public.ruta_final(f.folio))
  from public.partidas_estado where folio_id = de_folio
$$;

-- Igual que antes, y si ya se había creado uno, vuelve a quedar por crear.
create or replace function pedir_final() returns trigger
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
    continue when not exists (select from public.entregas where folio_id = de_folio);
    -- Aunque falte un precio para hacer el nuevo, el anterior ya no vale.
    update public.finales q set hecho = null from public.folios f
      where q.folio_id = de_folio and f.id = de_folio and q.hecho <> public.ruta_final(f.folio);
    continue when not public.listo_para_final(de_folio);
    insert into public.finales (folio_id, servidor) values (de_folio, este)
      on conflict (folio_id) do update set intentos = 0;
    perform public.llamar_final(de_folio);
  end loop;
  return null;
end $$;

-- Igual que antes, para los que están por crear. También aparta el folio, para no trabarse con una entrega.
create or replace function reintentar_finales() returns void
language plpgsql set search_path = '' as $$
declare f public.finales; motivo text;
begin
  for f in select q.* from public.finales q join public.folios fo on fo.id = q.folio_id
    where q.hecho is null
      and q.llamado_en <= now() - least(q.intentos, 12) * interval '5 minutes'
      and public.listo_para_final(q.folio_id)
    for update of fo, q skip locked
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

-- Anota el PDF ya guardado. Repetirlo no lo duplica. Si mientras se creaba llegó otra entrega, su archivo
-- es otro: no se anota este, y el de ella ya se pidió.
create or replace function anotar_final(clave_pedida uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare de_folio uuid; archivo text;
begin
  select f.id into de_folio from public.finales q join public.folios f on f.id = q.folio_id
    where q.clave = clave_pedida for update of f; -- Uno a la vez por folio, igual que al entregar.
  select ob.name into archivo
  from public.folios f
  join storage.objects ob on ob.bucket_id = 'archivos' and ob.name = public.ruta_final(f.folio)
  where f.id = de_folio;
  if archivo is null then raise exception 'No se guardó el archivo'; end if;
  insert into public.archivos (folio_id, tipo, ruta) values (de_folio, 'final', archivo) on conflict do nothing;
  update public.finales set hecho = archivo where folio_id = de_folio;
  update public.bitacora set resuelto_en = now()
    where folio_id = de_folio and operacion = 'pdf_final' and resuelto_en is null;
end $$;
