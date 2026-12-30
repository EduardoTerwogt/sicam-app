-- Base de SICAM (#5). Los permisos por usuario llegan con el #6: hasta entonces
-- nadie entra por la API.

-- Clientes: una empresa tiene varias obras y una obra, varios contactos. Un contacto
-- es de una empresa y puede estar en varias de sus obras, o en ninguna.
-- "unida_a" enlaza un repetido con el que queda; no se borra ninguno.
create table empresas (
  id uuid primary key default gen_random_uuid(),
  nombre text not null check (btrim(nombre) <> ''),
  iva_usual boolean,
  unida_a uuid references empresas check (unida_a <> id),
  creado_en timestamptz not null default now()
);
create unique index on empresas (upper(btrim(nombre)));

create table obras (
  id uuid primary key default gen_random_uuid(),
  empresa_id uuid not null references empresas,
  nombre text not null check (btrim(nombre) <> ''),
  unida_a uuid references obras check (unida_a <> id),
  creado_en timestamptz not null default now()
);
create unique index on obras (empresa_id, upper(btrim(nombre)));

create table contactos (
  id uuid primary key default gen_random_uuid(),
  empresa_id uuid not null references empresas,
  nombre text not null check (btrim(nombre) <> ''),
  correo text,
  telefono text,
  unida_a uuid references contactos check (unida_a <> id),
  creado_en timestamptz not null default now()
);
create unique index on contactos (empresa_id, upper(btrim(nombre)));

create table obra_contactos (
  obra_id uuid not null references obras,
  contacto_id uuid not null references contactos,
  quitado_en timestamptz,
  primary key (obra_id, contacto_id)
);
create index on obra_contactos (contacto_id);

create table productos (
  id uuid primary key default gen_random_uuid(),
  descripcion text not null check (btrim(descripcion) <> ''),
  categoria text,
  unida_a uuid references productos check (unida_a <> id),
  creado_en timestamptz not null default now()
);
create unique index on productos (upper(btrim(descripcion)));

create table proveedores (
  id uuid primary key default gen_random_uuid(),
  nombre text not null check (btrim(nombre) <> ''),
  ubicacion text,
  creado_en timestamptz not null default now()
);
create unique index on proveedores (upper(btrim(nombre)));

-- Folios. SIC033, SIC999, SIC1000: tres dígitos como mínimo.
create table folios (
  id uuid primary key default gen_random_uuid(),
  numero integer not null unique check (numero > 0),
  folio text not null unique generated always as (
    'SIC' || case when numero < 1000 then lpad(numero::text, 3, '0') else numero::text end
  ) stored,
  version_vigente_id uuid not null
);

-- La fecha y quién hizo el folio son los de su versión 1. Los datos del cliente y el nombre
-- del producto viven solo en su catálogo; lo que se cambia queda en "cambios" y en el PDF.
create table versiones (
  id uuid primary key default gen_random_uuid(),
  folio_id uuid not null references folios,
  numero integer not null check (numero > 0),
  empresa_id uuid not null references empresas,
  obra_id uuid references obras,
  contacto_id uuid references contactos,
  creado_en timestamptz not null default now(),
  creado_por uuid default auth.uid() references auth.users,
  unique (folio_id, numero),
  unique (folio_id, id)
);
create index on versiones (empresa_id);

-- Se revisa al terminar la operación, porque folio y versión nacen juntos.
alter table folios add foreign key (id, version_vigente_id)
  references versiones (folio_id, id) deferrable initially deferred;

-- La partida es la identidad que comparten las versiones; lo entregado se liga a ella.
create table partidas (
  id uuid primary key default gen_random_uuid(),
  folio_id uuid not null references folios,
  unique (folio_id, id)
);

-- Un renglón es un producto o una nota: texto del PDF que no se entrega.
create table version_partidas (
  folio_id uuid not null,
  version_id uuid not null,
  partida_id uuid not null,
  orden integer not null,
  producto_id uuid references productos,
  nota text check (btrim(nota) <> ''),
  cantidad numeric check (cantidad > 0),
  primary key (version_id, partida_id),
  unique (version_id, orden),
  foreign key (folio_id, version_id) references versiones (folio_id, id),
  foreign key (folio_id, partida_id) references partidas (folio_id, id),
  check ((producto_id is null) = (nota is not null)),
  check (nota is null or cantidad is null)
);
create index on version_partidas (partida_id);
create index on version_partidas (producto_id);

-- Precios: en tablas propias, que el operador nunca recibe.
create table precios_producto (
  id uuid primary key default gen_random_uuid(),
  producto_id uuid not null references productos,
  unitario numeric not null check (unitario >= 0),
  creado_en timestamptz not null default now(),
  creado_por uuid default auth.uid() references auth.users
);
create index on precios_producto (producto_id, creado_en desc);

create table version_precios (
  version_id uuid primary key references versiones,
  con_iva boolean not null,
  descuento_tipo text check (descuento_tipo in ('porcentaje', 'monto')),
  descuento numeric check (descuento >= 0),
  check ((descuento_tipo is null) = (descuento is null)),
  check (descuento_tipo <> 'porcentaje' or descuento <= 100)
);

-- Un producto sin renglón aquí es "Falta precio".
create table partida_precios (
  version_id uuid not null,
  partida_id uuid not null,
  unitario numeric not null check (unitario >= 0),
  primary key (version_id, partida_id),
  foreign key (version_id, partida_id) references version_partidas (version_id, partida_id)
);

-- Pagos anotados en la hoja Ingresos. Con renglón, está pagado; la fecha es texto porque así
-- se anota hoy. Se conservan para los reportes futuros.
create table cobros (
  folio_id uuid primary key references folios,
  forma text,
  fecha text
);

-- Lo que se registra sin señal trae su "id" desde el celular: reenviarlo no duplica.
-- La fecha solo falta en datos anteriores que no la tienen.
create table entregas (
  id uuid primary key,
  folio_id uuid not null references folios,
  recibe text,
  telefono text,
  comentarios text,
  entregada_en timestamptz,
  recibida_en timestamptz not null default now(),
  creado_por uuid default auth.uid() references auth.users,
  unique (folio_id, id)
);

-- Sin cantidad solo si la partida no la tenía al entregarse: se entregó completa. Cero es una
-- entrega repetida, cuando ya no faltaba nada.
create table entrega_partidas (
  folio_id uuid not null,
  entrega_id uuid not null,
  partida_id uuid not null,
  cantidad numeric check (cantidad >= 0),
  primary key (entrega_id, partida_id),
  foreign key (folio_id, entrega_id) references entregas (folio_id, id),
  foreign key (folio_id, partida_id) references partidas (folio_id, id)
);
create index on entrega_partidas (partida_id);

-- Guarda las piezas canceladas en ese momento: lo que se agregue después sigue pendiente.
-- Cancelar un folio es un renglón por cada partida pendiente. Sin cantidad, igual que en
-- las entregas. Reactivar llena "reactivada_en".
create table cancelaciones (
  id uuid primary key default gen_random_uuid(),
  folio_id uuid not null references folios,
  partida_id uuid not null,
  cantidad numeric check (cantidad >= 0),
  creado_en timestamptz not null default now(),
  creado_por uuid default auth.uid() references auth.users,
  reactivada_en timestamptz,
  reactivada_por uuid references auth.users,
  foreign key (folio_id, partida_id) references partidas (folio_id, id)
);
create index on cancelaciones (partida_id);

-- Costos y estatus de maquinaria se agregan, no se cambian: vale el más reciente.
create table costos (
  id uuid primary key,
  partida_id uuid not null references partidas,
  proveedor_id uuid references proveedores,
  unitario_sin_iva numeric not null check (unitario_sin_iva >= 0),
  iva numeric not null generated always as (unitario_sin_iva * 0.16) stored,
  unitario_con_iva numeric not null generated always as (unitario_sin_iva * 1.16) stored,
  registrado_en timestamptz,
  creado_por uuid default auth.uid() references auth.users
);
create index on costos (partida_id, registrado_en desc nulls last);

create table maquinaria_estatus (
  id uuid primary key,
  partida_id uuid not null references partidas,
  estatus text not null check (
    estatus in ('En obra', 'Renovación', 'Pendiente de recolección', 'Ya recolectada')
  ),
  registrado_en timestamptz,
  creado_por uuid default auth.uid() references auth.users
);
create index on maquinaria_estatus (partida_id, registrado_en desc nulls last);

create table archivos (
  id uuid primary key default gen_random_uuid(),
  folio_id uuid not null references folios,
  version_id uuid,
  entrega_id uuid,
  tipo text not null check (tipo in ('firma', 'foto', 'comprobante', 'cotizacion', 'final')),
  ruta text,
  drive_id text,
  en_drive_desde timestamptz,
  creado_en timestamptz not null default now(),
  foreign key (folio_id, version_id) references versiones (folio_id, id),
  foreign key (folio_id, entrega_id) references entregas (folio_id, id),
  check (ruta is not null or drive_id is not null)
);
create index on archivos (folio_id);

create table avisos (
  id uuid primary key default gen_random_uuid(),
  folio_id uuid not null references folios,
  para text not null check (para in ('total', 'operador')),
  tipo text not null check (
    tipo in ('falta_precio', 'por_cancelarse', 'vencido', 'cambio', 'cancelado', 'entrega_repetida')
  ),
  detalle text,
  creado_en timestamptz not null default now(),
  atendido_en timestamptz,
  check (para = 'total' or tipo in ('cambio', 'cancelado', 'entrega_repetida'))
);
create index on avisos (folio_id);

-- Errores y envíos atorados.
create table bitacora (
  id uuid primary key default gen_random_uuid(),
  folio_id uuid references folios,
  usuario uuid default auth.uid() references auth.users,
  operacion text not null,
  datos jsonb,
  error text not null,
  intentos integer not null default 1 check (intentos > 0),
  creado_en timestamptz not null default now(),
  resuelto_en timestamptz
);

-- Cómo estaba cada dato antes de cambiarlo. Incluye precios: el operador nunca la lee.
create table cambios (
  id bigint generated always as identity primary key,
  tabla text not null,
  usuario uuid default auth.uid(),
  antes jsonb not null,
  despues jsonb not null,
  creado_en timestamptz not null default now()
);

create function guardar_cambio() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.cambios (tabla, antes, despues)
  values (tg_table_name, to_jsonb(old), to_jsonb(new));
  return null;
end $$;

create function impedir() returns trigger
language plpgsql set search_path = '' as $$
begin
  raise exception 'Los datos de % nunca se borran ni se reescriben', tg_table_name;
end $$;

-- La empresa que queda después de unir repetidas.
create function empresa_vigente(empresa uuid) returns uuid
language sql stable set search_path = '' as $$
  with recursive cadena as (
    select id, unida_a from public.empresas where id = empresa
    union
    select e.id, e.unida_a from public.empresas e join cadena c on e.id = c.unida_a
  )
  select id from cadena where unida_a is null
$$;

-- Obra y contacto deben ser de la misma empresa, contando las unidas.
create function revisar_cliente() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  de_obra uuid := (select public.empresa_vigente(empresa_id) from public.obras where id = new.obra_id);
  de_contacto uuid := (select public.empresa_vigente(empresa_id) from public.contactos where id = new.contacto_id);
  de_version uuid;
begin
  if tg_table_name = 'versiones' then
    de_version := public.empresa_vigente(new.empresa_id);
  end if;
  if de_obra <> de_contacto or de_obra <> de_version or de_contacto <> de_version then
    raise exception 'La obra y el contacto deben ser de la misma empresa' using errcode = '23514';
  end if;
  return new;
end $$;
create trigger revisar_cliente before insert on versiones
  for each row execute function revisar_cliente();
create trigger revisar_cliente before insert or update on obra_contactos
  for each row execute function revisar_cliente();

-- Un repetido se une a uno que sigue vigente; así nunca se forma un círculo.
create function revisar_union() returns trigger
language plpgsql security definer set search_path = '' as $$
declare vigente boolean;
begin
  perform pg_advisory_xact_lock(hashtext(tg_table_name)); -- Una unión a la vez.
  execute format('select unida_a is null from public.%I where id = $1', tg_table_name)
    into vigente using new.unida_a;
  if not vigente then
    raise exception 'Solo se puede unir a un registro vigente' using errcode = '23514';
  end if;
  return new;
end $$;

-- Falta = pedido - entregado - cancelado, sobre la versión vigente. Lo entregado de una
-- partida que ya no está en esa versión se conserva, con pedido en cero.
create view partidas_estado with (security_invoker = true) as
select
  p.folio_id, p.id as partida_id, v.orden, v.producto_id, coalesce(pr.descripcion, v.nota) as descripcion,
  v.pedido, e.entregado, x.cancelado,
  case when v.pedido is not null
    then greatest(v.pedido - e.entregado - x.cancelado, 0) end as falta,
  case when v.pedido is null then not e.hay and not x.hay
    else v.pedido > e.entregado + x.cancelado end as pendiente,
  e.hay as con_entrega,
  x.hay as con_cancelacion
from partidas p
join folios f on f.id = p.folio_id
cross join lateral (
  select vp.*, ve.id = f.version_vigente_id as vigente,
    case when ve.id = f.version_vigente_id then vp.cantidad else 0 end as pedido
  from version_partidas vp join versiones ve on ve.id = vp.version_id
  where vp.partida_id = p.id
  order by ve.id = f.version_vigente_id desc, ve.numero desc
  limit 1
) v
left join productos pr on pr.id = v.producto_id
cross join lateral (
  select count(*) filter (where cantidad is distinct from 0) > 0 as hay,
    case when bool_or(cantidad is null) then greatest(v.pedido, sum(cantidad), 0)
      else coalesce(sum(cantidad), 0) end as entregado
  from entrega_partidas where partida_id = p.id
) e
cross join lateral (
  select count(*) > 0 as hay,
    case when bool_or(cantidad is null) then greatest(v.pedido - e.entregado, 0)
      else least(coalesce(sum(cantidad), 0), greatest(v.pedido - e.entregado, 0)) end as cancelado
  from cancelaciones where partida_id = p.id and reactivada_en is null
) x
where e.hay or (v.vigente and v.producto_id is not null);

create view folios_estado with (security_invoker = true) as
select f.id as folio_id, f.folio,
  case
    when bool_or(p.pendiente) and bool_or(p.con_entrega) then 'En parte'
    when bool_or(p.pendiente) then 'Pendiente'
    when bool_or(p.con_entrega) then 'Entregado'
    when bool_or(p.con_cancelacion) then 'Cancelado'
    else 'Pendiente'
  end as estatus
from folios f left join partidas_estado p on p.folio_id = f.id
group by f.id;

-- Lo entregado o cancelado sin cantidad se fija en piezas en cuanto la versión vigente la
-- tiene, para que otra posterior no lo cambie. Las partidas de una versión se guardan antes
-- de hacerla vigente.
create function fijar_piezas() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.entrega_partidas e set cantidad = case when n.orden = 1 then n.piezas else 0 end
  from (
    select ep.entrega_id, ep.partida_id, row_number() over (partition by ep.partida_id) as orden,
      pe.entregado - (select coalesce(sum(cantidad), 0) from public.entrega_partidas
        where partida_id = ep.partida_id) as piezas
    from public.entrega_partidas ep join public.partidas_estado pe using (partida_id)
    where ep.folio_id = new.id and ep.cantidad is null and pe.pedido > 0
  ) n where e.entrega_id = n.entrega_id and e.partida_id = n.partida_id;

  update public.cancelaciones c set cantidad = case when n.orden = 1 then n.piezas else 0 end
  from (
    select ca.id, row_number() over (partition by ca.partida_id) as orden,
      pe.cancelado - (select coalesce(sum(cantidad), 0) from public.cancelaciones
        where partida_id = ca.partida_id and reactivada_en is null) as piezas
    from public.cancelaciones ca join public.partidas_estado pe using (partida_id)
    where ca.folio_id = new.id and ca.cantidad is null and ca.reactivada_en is null
      and pe.pedido > 0
  ) n where c.id = n.id;
  return null;
end $$;
create trigger fijar_piezas after update of version_vigente_id on folios
  for each row execute function fijar_piezas();

-- Al llegar sin cantidad toma lo que falta. No se cancela más de lo que falta; una entrega
-- de más sí se guarda, porque ya ocurrió.
create function completar_piezas() returns trigger
language plpgsql security definer set search_path = '' as $$
declare falta_ahora numeric;
begin
  perform from public.folios where id = new.folio_id for update; -- Un registro a la vez por folio.
  select falta into falta_ahora from public.partidas_estado
    where partida_id = new.partida_id and pedido > 0;
  if tg_table_name = 'cancelaciones' and new.cantidad > coalesce(falta_ahora, 0) then
    raise exception 'No se puede cancelar más de lo que falta' using errcode = '23514';
  end if;
  new.cantidad := coalesce(new.cantidad, falta_ahora);
  return new;
end $$;
create trigger completar_piezas before insert on entrega_partidas
  for each row execute function completar_piezas();
create trigger completar_piezas before insert on cancelaciones
  for each row execute function completar_piezas();

-- Si llega una entrega de algo que se había cancelado, esas piezas dejan de contar como canceladas.
create function descontar_cancelado() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.cancelaciones c set cantidad = n.piezas
  from (
    select ca.id, greatest(least(ca.cantidad, pe.cancelado - coalesce(sum(ca.cantidad) over (
      order by ca.creado_en, ca.id rows between unbounded preceding and 1 preceding), 0)), 0) as piezas
    from public.cancelaciones ca join public.partidas_estado pe using (partida_id)
    where ca.partida_id = new.partida_id and ca.reactivada_en is null and pe.pedido > 0
  ) n where c.id = n.id and c.cantidad > n.piezas;
  return null;
end $$;
create trigger descontar_cancelado after insert on entrega_partidas
  for each row execute function descontar_cancelado();

-- Una obra o un contacto no cambia de empresa.
create trigger misma_empresa before update of empresa_id on obras
  for each row when (old.empresa_id <> new.empresa_id) execute function impedir();
create trigger misma_empresa before update of empresa_id on contactos
  for each row when (old.empresa_id <> new.empresa_id) execute function impedir();

do $$
declare t text;
begin
  foreach t in array array['empresas', 'obras', 'contactos', 'productos'] loop
    execute format('create trigger revisar_union before insert or update of unida_a on public.%I
      for each row when (new.unida_a is not null) execute function public.revisar_union()', t);
  end loop;
  for t in select tablename from pg_tables where schemaname = 'public' loop
    execute format('alter table public.%I enable row level security', t);
    execute format('create trigger sin_borrar before delete on public.%I
      for each statement execute function public.impedir()', t);
    if t in ('versiones', 'version_partidas', 'costos', 'maquinaria_estatus', 'cambios') then
      execute format('create trigger sin_cambiar before update on public.%I
        for each statement execute function public.impedir()', t);
    elsif t <> 'bitacora' then
      execute format('create trigger guardar_cambio after update on public.%I
        for each row when (old is distinct from new)
        execute function public.guardar_cambio()', t);
    end if;
  end loop;
end $$;

-- El servidor lee, agrega y cambia; nada más.
revoke all on all tables in schema public from anon, authenticated, service_role;
grant select, insert, update on all tables in schema public to service_role;
alter default privileges in schema public revoke all on tables from anon, authenticated, service_role;
alter default privileges in schema public grant select, insert, update on tables to service_role;
revoke execute on function guardar_cambio(), impedir(), empresa_vigente(uuid), revisar_cliente(),
  revisar_union(), fijar_piezas(), completar_piezas(), descontar_cancelado()
  from public, anon, authenticated;
-- Quitar el permiso a "public" solo funciona sin indicar el esquema.
alter default privileges in schema public revoke execute on functions from anon, authenticated;
alter default privileges revoke execute on functions from public;
