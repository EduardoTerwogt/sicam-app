-- Lo que solo ve el vendedor y no mueve el folio: un precio completado y el estado del PDF final (#112).
-- Cada equipo suyo se entera con la misma revisión. Va aparte de "folios_indice", que el operador sí lee.
create table cambios_de_venta (
  id boolean primary key default true check (id),
  numero bigint not null default 0
);
insert into cambios_de_venta default values;
alter table cambios_de_venta enable row level security;
create policy leer on cambios_de_venta for select to authenticated using ((select public.permiso()) = 'total');
grant select on cambios_de_venta to authenticated;
create trigger sin_borrar before delete on cambios_de_venta for each statement execute function impedir();

create function al_cambiar_venta() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  -- El mismo turno que "indexar": si cada quien apartara primero lo suyo, se trabarían.
  perform pg_advisory_xact_lock(hashtext('folios_indice'));
  update public.cambios_de_venta set numero = numero + 1 where id; -- Sin "where", la API lo rechaza.
  return null;
end $$;
revoke execute on function al_cambiar_venta() from public, anon, authenticated;

-- Al terminar de guardar, para no hacer esperar a los demás.
create constraint trigger avisar_de_venta after insert on partida_precios
  deferrable initially deferred for each row execute function al_cambiar_venta();
create constraint trigger avisar_de_venta after insert on finales
  deferrable initially deferred for each row execute function al_cambiar_venta();
create constraint trigger avisar_de_cambio after update on finales
  deferrable initially deferred for each row when (old.hecho is distinct from new.hecho) execute function al_cambiar_venta();
create constraint trigger avisar_de_venta after insert on bitacora
  deferrable initially deferred for each row when (new.operacion = 'pdf_final') execute function al_cambiar_venta();

-- Lo que cambió desde "conocida", la huella de la última respuesta, en partes de 500 folios. Si no se
-- reconoce, todo desde el principio. Nulo si nada cambió.
create or replace function cambios_sin_senal(conocida text default null) returns jsonb
language plpgsql stable set search_path = '' as $$
declare
  suya text[] := regexp_match(conocida, '^(\d{1,18}) ([0-9a-f-]{36}) (\w+)$');
  desde bigint;
  cuales uuid[];
  ultimo record;
  resto jsonb;
  huella_resto text;
begin
  -- Sin esto, un usuario desactivado recibiría todo vacío y parecería que no falta nada.
  if public.permiso() is null then
    raise exception 'No tienes permiso para ver entregas' using errcode = '42501';
  end if;
  resto := jsonb_build_object(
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
  -- Solo entra en la huella, y el operador no la puede leer: no recibe nada nuevo.
  huella_resto := md5(concat(resto, (select numero from public.cambios_de_venta)));

  -- Un movimiento solo crece: si el suyo es menor o el folio no existe, es de otra base.
  if exists (select from public.folios_indice where folio_id = suya[2]::uuid and movimiento >= suya[1]::bigint) then
    desde := suya[1]::bigint;
  end if;
  select array_agg(i.folio_id order by i.movimiento) into cuales from (
    select folio_id, movimiento from public.folios_indice
    where movimiento > coalesce(desde, 0) order by movimiento limit 500
  ) i;
  if cuales is null and desde is not null and huella_resto = suya[3] then return null; end if;
  select folio_id, movimiento into ultimo from public.folios_indice where folio_id = cuales[cardinality(cuales)];

  -- Proveedores y avisos, solo si cambiaron.
  return case when desde is null or huella_resto is distinct from suya[3] then resto else '{}' end || jsonb_build_object(
    'folios', public.folios_sin_senal(coalesce(cuales, '{}')),
    'parcial', desde is not null, -- Se suman a los que ya tiene; si no, los reemplazan.
    'siguen', exists (select from public.folios_indice where movimiento > ultimo.movimiento),
    'huella', concat_ws(' ', coalesce(ultimo.movimiento, desde, 0),
      coalesce(ultimo.folio_id::text, suya[2], 'nada'), huella_resto)
  );
end $$;
