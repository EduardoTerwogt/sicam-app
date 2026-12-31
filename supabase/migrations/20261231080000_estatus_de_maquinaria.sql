-- Cambiar el estatus de un equipo en renta (#25). Cada cambio se agrega: vale el más reciente.
-- "clave" la crea el celular una vez por cambio: reenviarla no lo duplica.
create function guardar_estatus(clave uuid, datos jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare de_partida uuid;
begin
  if public.permiso() is null then
    raise exception 'No tienes permiso para cambiar el estatus' using errcode = '42501';
  end if;
  if datos ->> 'fecha' is null then raise exception 'Falta la fecha'; end if;
  if (datos ->> 'estatus' in ('En obra', 'Renovación', 'Pendiente de recolección', 'Ya recolectada')) is not true then
    raise exception 'Falta el estatus';
  end if;
  select pe.partida_id into de_partida
    from public.partidas_estado pe join public.folios f on f.id = pe.folio_id
    where f.folio = datos ->> 'folio' and pe.partida_id = (datos ->> 'partida')::uuid
      and pe.producto_id is not null and pe.descripcion like '%|%';
  if de_partida is null then raise exception 'No es un equipo en renta de este folio'; end if;

  insert into public.maquinaria_estatus (id, partida_id, estatus, registrado_en)
    -- Un celular con la hora adelantada taparía los cambios que sigan.
    values (clave, de_partida, datos ->> 'estatus', least((datos ->> 'fecha')::timestamptz, now()))
    on conflict (id) do nothing;
end $$;
revoke execute on function guardar_estatus(uuid, jsonb) from public, anon, authenticated;
grant execute on function guardar_estatus(uuid, jsonb) to authenticated;
