-- Registrar una entrega (#19): firma y fotos primero, y después todo lo demás o nada.

update storage.buckets set allowed_mime_types = array['application/pdf', 'image/jpeg', 'image/png']
  where id = 'archivos';

-- El nombre lleva la huella del contenido: reintentar repite el nombre y no encima otra foto.
create policy guardar_evidencia on storage.objects for insert to authenticated
  with check (bucket_id = 'archivos' and (select public.permiso()) is not null
    and name ~ '^SIC\d{3,}/entrega-[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}/(firma-[0-9a-f]{32}\.png|foto[123]-[0-9a-f]{32}\.jpg)$'
    and exists (select from public.folios f where f.folio = split_part(objects.name, '/', 1)));

-- Lo que se envió, para reconocer un reintento.
alter table entregas add column huella text;

-- "clave" la crea el celular una vez por entrega: reenviarla no la duplica. Entregar de más no
-- se rechaza: si dos personas entregan lo mismo, ambas entregas ya ocurrieron.
create function guardar_entrega(clave uuid, datos jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  huella_nueva text := md5((datos - 'fecha')::text); -- La hora cambia si se vuelve a tocar "Guardar".
  huella_anterior text;
  quien text := public.nombre_limpio(datos ->> 'recibe');
  su_telefono text := nullif(btrim(datos ->> 'telefono'), '');
  de_folio uuid;
  carpeta text;
  partes text[];
begin
  if public.permiso() is null then
    raise exception 'No tienes permiso para entregar' using errcode = '42501';
  end if;
  select f.id, f.folio || '/entrega-' || clave || '/' into de_folio, carpeta
    from public.folios f where f.folio = datos ->> 'folio' for update; -- Una a la vez por folio.
  if de_folio is null then raise exception 'No existe el folio'; end if;

  select e.huella into huella_anterior from public.entregas e where e.id = clave;
  if found then
    if huella_anterior = huella_nueva then return; end if;
    raise exception 'Ya se había guardado, sin tus últimos cambios' using errcode = 'SIC01';
  end if;

  if quien is null then raise exception 'Falta quién recibe'; end if;
  if su_telefono is null then raise exception 'Falta el teléfono'; end if;
  if datos ->> 'fecha' is null then raise exception 'Falta la fecha'; end if;
  if jsonb_path_exists(datos, '$.partidas[*] ? (@.cantidad <= 0)')
    or not jsonb_path_exists(datos, '$.partidas[*]') then
    raise exception 'Falta cuántas piezas';
  end if;
  if exists (select from jsonb_array_elements(datos -> 'partidas') p where not exists (
      select from public.version_partidas v where v.partida_id = (p ->> 'id')::uuid
        and v.folio_id = de_folio and v.producto_id is not null)) then
    raise exception 'Un producto no es de este folio';
  end if;
  select array_agg(split_part(a, '-', 1)) into partes
    from jsonb_array_elements_text(datos -> 'archivos') a
    join storage.objects o on o.bucket_id = 'archivos' and o.name = carpeta || a;
  if (partes @> array['firma', 'foto1', 'foto2']
    and cardinality(partes) = jsonb_array_length(datos -> 'archivos')) is not true then
    raise exception 'Faltan la firma o las fotos';
  end if;

  insert into public.entregas (id, folio_id, recibe, telefono, comentarios, entregada_en, huella)
    values (clave, de_folio, quien, su_telefono, nullif(btrim(datos ->> 'comentarios'), ''),
      (datos ->> 'fecha')::timestamptz, huella_nueva);
  insert into public.entrega_partidas (folio_id, entrega_id, partida_id, cantidad)
    select de_folio, clave, (p ->> 'id')::uuid, (p ->> 'cantidad')::numeric
    from jsonb_array_elements(datos -> 'partidas') p;
  insert into public.archivos (folio_id, entrega_id, tipo, ruta)
    select de_folio, clave, case when a like 'firma%' then 'firma' else 'foto' end, carpeta || a
    from jsonb_array_elements_text(datos -> 'archivos') a;
end $$;
revoke execute on function guardar_entrega(uuid, jsonb) from public, anon, authenticated;
grant execute on function guardar_entrega(uuid, jsonb) to authenticated;
