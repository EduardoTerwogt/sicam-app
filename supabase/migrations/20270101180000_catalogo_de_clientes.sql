-- Catálogo de clientes (#104): consultar y corregir empresas, obras y contactos. Solo acceso total. El
-- historial queda en "cambios".

alter table obras add column palabras text[] not null generated always as (public.palabras(nombre)) stored;
alter table contactos add column palabras text[] not null generated always as (public.palabras(nombre)) stored;

-- "mover_folio" no alcanza: no se entera del correo ni de un contacto que ya no está en ningún folio vigente.
create constraint trigger avisar_de_cambio after update on contactos
  deferrable initially deferred for each row
  when ((old.nombre, old.telefono, old.correo) is distinct from (new.nombre, new.telefono, new.correo))
  execute function al_cambiar_venta();
create constraint trigger avisar_de_cambio after update on obras
  deferrable initially deferred for each row when (old.nombre <> new.nombre) execute function al_cambiar_venta();

-- Por empresa, obra o contacto: todas las palabras deben estar, con errores pequeños. Sin texto, todos
-- por nombre.
create function catalogo_clientes(texto text, cuantos integer default 100)
returns table (id uuid, nombre text, obras bigint, contactos bigint, folio text, cotizacion text)
language plpgsql stable set search_path = '' as $$
declare buscadas text[] := public.palabras(texto);
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para ver clientes' using errcode = '42501';
  end if;
  if buscadas = '{}' and btrim(texto) <> '' then return; end if; -- Un signo suelto no trae todo.
  return query
  with suyas as materialized (
    select e.id, unnest(e.palabras) as palabra from public.empresas e
    union select o.empresa_id, unnest(o.palabras) from public.obras o
    union select c.empresa_id, unnest(c.palabras) from public.contactos c
  ), parecidas as materialized (
    select * from public.parecidas(buscadas, array(select distinct s.palabra from suyas s))
  ), elegidas as materialized (
    select e.id, e.nombre, h.valor
    from public.empresas e
    left join (
      select x.id, sum(x.valor) as valor, count(*) as cuantas from (
        select s.id, p.lugar, min(p.valor) as valor from suyas s join parecidas p using (palabra) group by s.id, p.lugar
      ) x group by x.id
    ) h on h.id = e.id
    where e.unida_a is null and (buscadas = '{}' or h.cuantas = cardinality(buscadas))
    order by h.valor, e.nombre limit cuantos
  )
  select e.id, e.nombre,
    (select count(*) from public.obras o where o.empresa_id = e.id and o.unida_a is null),
    (select count(*) from public.contactos c where c.empresa_id = e.id and c.unida_a is null),
    u.folio, public.fecha_corta(u.creado_en)
  from elegidas e left join lateral public.ultima_cotizacion(e.id) u on true
  order by e.valor, e.nombre;
end $$;

create function ultima_cotizacion(empresa uuid) returns table (folio text, creado_en timestamptz)
language sql stable set search_path = '' as $$
  select f.folio, v.creado_en from public.versiones v join public.folios f on f.id = v.folio_id
  where v.empresa_id = empresa order by v.creado_en desc, f.numero desc limit 1
$$;

create function consultar_cliente(cual uuid) returns jsonb
language plpgsql stable set search_path = '' as $$
declare datos jsonb;
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para ver clientes' using errcode = '42501';
  end if;
  select jsonb_build_object(
    'id', e.id, 'nombre', e.nombre,
    'cotizacion', (select jsonb_build_object('folio', u.folio, 'fecha', public.fecha_corta(u.creado_en))
      from public.ultima_cotizacion(e.id) u),
    'obras', (select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'nombre', o.nombre) order by o.nombre), '[]')
      from public.obras o where o.empresa_id = e.id and o.unida_a is null),
    'contactos', (select coalesce(jsonb_agg(jsonb_build_object(
        'id', c.id, 'nombre', c.nombre, 'telefono', c.telefono, 'correo', c.correo,
        'obras', (select string_agg(o.nombre, ', ' order by o.nombre)
          from public.obra_contactos oc join public.obras o on o.id = oc.obra_id
          where oc.contacto_id = c.id and oc.quitado_en is null and o.unida_a is null)
      ) order by c.nombre), '[]')
      from public.contactos c where c.empresa_id = e.id and c.unida_a is null)
  ) into datos
  from public.empresas e where e.id = cual and e.unida_a is null;
  if datos is null then raise exception 'Ese cliente ya no está en el catálogo'; end if;
  return datos;
end $$;

-- "tabla" es empresas, obras o contactos. "antes" es lo que se veía al editar: si otra persona ya lo
-- cambió, no se pisa. Repetir el envío no cambia nada. Ambos llevan nombre y, de un contacto, teléfono
-- y correo.
create function editar_cliente(tabla text, cual uuid, antes jsonb, datos jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  nuevo jsonb := jsonb_build_object('nombre', public.nombre_limpio(datos ->> 'nombre'));
  previo jsonb := jsonb_build_object('nombre', antes ->> 'nombre');
  actual jsonb;
  suya uuid;
  repetido boolean;
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para editar clientes' using errcode = '42501';
  end if;
  if (tabla in ('empresas', 'obras', 'contactos')) is not true then raise exception 'No existe ese dato'; end if;
  if nuevo ->> 'nombre' is null then raise exception 'Falta el nombre'; end if;
  if tabla = 'contactos' then
    nuevo := nuevo || jsonb_build_object('telefono', nullif(btrim(datos ->> 'telefono'), ''),
      'correo', nullif(btrim(datos ->> 'correo'), ''));
    -- Nulo es deshacer: regresa a uno que no lo tenía.
    if nuevo ->> 'telefono' is null and datos -> 'telefono' is distinct from 'null' then
      raise exception 'Falta el teléfono';
    end if;
    previo := previo || jsonb_build_object('telefono', nullif(antes ->> 'telefono', ''),
      'correo', nullif(antes ->> 'correo', ''));
  end if;
  perform pg_advisory_xact_lock(hashtext('guardar_cotizacion')); -- Ahí también nacen y cambian.

  case tabla
    when 'empresas' then
      select jsonb_build_object('nombre', nombre) into actual from public.empresas
        where id = cual and unida_a is null;
      repetido := exists (select from public.empresas
        where id <> cual and public.nombre_simple(nombre) = public.nombre_simple(nuevo ->> 'nombre'));
    when 'obras' then
      select jsonb_build_object('nombre', nombre), empresa_id into actual, suya from public.obras
        where id = cual and unida_a is null;
      repetido := exists (select from public.obras where empresa_id = suya
        and id <> cual and public.nombre_simple(nombre) = public.nombre_simple(nuevo ->> 'nombre'));
    else
      select jsonb_build_object('nombre', nombre, 'telefono', nullif(telefono, ''), 'correo', nullif(correo, '')),
        empresa_id into actual, suya from public.contactos where id = cual and unida_a is null;
      repetido := exists (select from public.contactos where empresa_id = suya
        and id <> cual and public.nombre_simple(nombre) = public.nombre_simple(nuevo ->> 'nombre'));
  end case;
  if actual is null then raise exception 'Ese dato ya no está en el catálogo'; end if;
  if actual = nuevo then return; end if;
  if actual <> previo then raise exception 'Otra persona ya cambió estos datos'; end if;
  if repetido and nuevo ->> 'nombre' <> actual ->> 'nombre' then
    raise exception '%', case tabla when 'empresas' then 'Ya existe esa empresa. Usa “Unir repetida”'
      when 'obras' then 'Ya existe esa obra. Usa “Unir repetida”'
      else 'Ya existe ese contacto. Usa “Unir repetido”' end;
  end if;

  case tabla
    when 'empresas' then update public.empresas set nombre = nuevo ->> 'nombre' where id = cual;
    when 'obras' then update public.obras set nombre = nuevo ->> 'nombre' where id = cual;
    else update public.contactos set nombre = nuevo ->> 'nombre', telefono = nuevo ->> 'telefono',
      correo = nuevo ->> 'correo' where id = cual;
  end case;
end $$;

revoke execute on function catalogo_clientes(text, integer), ultima_cotizacion(uuid), consultar_cliente(uuid),
  editar_cliente(text, uuid, jsonb, jsonb) from public, anon, authenticated;
grant execute on function catalogo_clientes(text, integer), ultima_cotizacion(uuid), consultar_cliente(uuid),
  editar_cliente(text, uuid, jsonb, jsonb) to authenticated;
