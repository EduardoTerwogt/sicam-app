-- Usuarios y permisos (#6). La base decide qué lee cada quien; la pantalla solo lo muestra.
-- Cada ticket que guarda algo agrega su propia función: aquí nadie escribe directo.

create table usuarios (
  id uuid primary key references auth.users,
  nombre text not null check (btrim(nombre) <> ''),
  permiso text not null check (permiso in ('total', 'operador')),
  activo boolean not null default true,
  creado_en timestamptz not null default now()
);
alter table usuarios enable row level security;
create trigger sin_borrar before delete on usuarios
  for each statement execute function impedir();
create trigger guardar_cambio after update on usuarios
  for each row when (old is distinct from new) execute function guardar_cambio();

-- Desactivado, tampoco puede iniciar sesión ni renovarla.
create function aplicar_activo() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update auth.users set banned_until = case when new.activo then null else '2999-12-31'::timestamptz end
    where id = new.id;
  return null;
end $$;
create trigger aplicar_activo after insert or update of activo on usuarios
  for each row execute function aplicar_activo();

-- El permiso de quien pregunta. Nulo si no tiene o está desactivado, aunque su sesión siga abierta.
create function permiso() returns text
language sql stable security definer set search_path = '' as $$
  select permiso from public.usuarios where id = auth.uid() and activo
$$;
revoke execute on function aplicar_activo(), permiso() from public, anon, authenticated;
grant execute on function permiso() to authenticated;

-- Una tabla nueva nace cerrada: nadie la lee hasta darle su política.
do $$
declare t text;
begin
  -- Solo acceso total: precios de venta, cobros, historial de cambios, errores y usuarios.
  foreach t in array array['precios_producto', 'version_precios', 'partida_precios', 'cobros',
    'cambios', 'bitacora', 'usuarios'] loop
    execute format('create policy leer on public.%I for select to authenticated
      using ((select public.permiso()) = ''total'')', t);
  end loop;
  foreach t in array array['empresas', 'obras', 'contactos', 'obra_contactos', 'productos',
    'proveedores', 'folios', 'versiones', 'partidas', 'version_partidas', 'entregas',
    'entrega_partidas', 'cancelaciones', 'costos', 'maquinaria_estatus'] loop
    execute format('create policy leer on public.%I for select to authenticated
      using ((select public.permiso()) in (''total'', ''operador''))', t);
  end loop;
end $$;

-- La cotización y el final llevan precios.
create policy leer on archivos for select to authenticated using (
  (select permiso()) = 'total'
  or ((select permiso()) = 'operador' and tipo in ('firma', 'foto', 'comprobante')));
create policy leer on avisos for select to authenticated using (
  (select permiso()) = 'total' or ((select permiso()) = 'operador' and para = 'operador'));

grant select on all tables in schema public to authenticated;
