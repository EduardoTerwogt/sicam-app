-- Modificar un folio con versiones (#13). Lo entregado no cambia de cantidad ni de precio, y cada
-- cancelación pertenece a su versión: la nueva parte de las piezas vigentes.

alter table cancelaciones add column version_id uuid;
update cancelaciones c set version_id = f.version_vigente_id from folios f where f.id = c.folio_id;
set constraints all immediate; -- Sin esto no se puede seguir cambiando la tabla.
alter table cancelaciones alter column version_id set not null,
  add foreign key (folio_id, version_id) references versiones (folio_id, id);

-- Igual que antes, pero solo resta lo cancelado en la versión vigente.
create or replace view partidas_estado with (security_invoker = true) as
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
  from cancelaciones where partida_id = p.id and version_id = f.version_vigente_id and reactivada_en is null
) x
where e.hay or (v.vigente and v.producto_id is not null);

-- Lo cancelado sin cantidad ya no se fija: su versión no cambia.
create or replace function fijar_piezas() returns trigger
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
  return null;
end $$;

-- Igual que antes, y la cancelación toma la versión vigente.
create or replace function completar_piezas() returns trigger
language plpgsql security definer set search_path = '' as $$
declare falta_ahora numeric; vigente uuid;
begin
  -- Un registro a la vez por folio.
  select version_vigente_id into vigente from public.folios where id = new.folio_id for update;
  select falta into falta_ahora from public.partidas_estado
    where partida_id = new.partida_id and pedido > 0;
  if tg_table_name = 'cancelaciones' then
    new.version_id := vigente;
    if new.cantidad > coalesce(falta_ahora, 0) then
      raise exception 'No se puede cancelar más de lo que falta' using errcode = '23514';
    end if;
  end if;
  new.cantidad := coalesce(new.cantidad, falta_ahora);
  return new;
end $$;

create or replace function descontar_cancelado() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.cancelaciones c set cantidad = n.piezas
  from (
    select ca.id, greatest(least(ca.cantidad, pe.cancelado - coalesce(sum(ca.cantidad) over (
      order by ca.creado_en, ca.id rows between unbounded preceding and 1 preceding), 0)), 0) as piezas
    from public.cancelaciones ca join public.partidas_estado pe using (partida_id)
    join public.folios f on f.id = ca.folio_id and f.version_vigente_id = ca.version_id
    where ca.partida_id = new.partida_id and ca.reactivada_en is null and pe.pedido > 0
  ) n where c.id = n.id and c.cantidad > n.piezas;
  return null;
end $$;

-- El cliente de una cotización. Sin id es nuevo; si alguien ya lo agregó con ese nombre, se usa ese.
create function resolver_cliente(datos jsonb, out empresa uuid, out obra uuid, out contacto uuid)
language plpgsql set search_path = '' as $$
declare
  nombre_empresa text := public.nombre_limpio(datos #>> '{empresa,nombre}');
  nombre_obra text := public.nombre_limpio(datos #>> '{obra,nombre}');
  nombre_contacto text := public.nombre_limpio(datos #>> '{contacto,nombre}');
  correo_nuevo text := nullif(btrim(datos #>> '{contacto,correo}'), '');
  telefono_nuevo text := nullif(btrim(datos #>> '{contacto,telefono}'), '');
begin
  empresa := datos #>> '{empresa,id}';
  obra := datos #>> '{obra,id}';
  contacto := datos #>> '{contacto,id}';
  if empresa is null and nombre_empresa is null then raise exception 'Falta la empresa'; end if;
  if contacto is null and nombre_contacto is null then raise exception 'Falta el contacto'; end if;
  if telefono_nuevo is null then raise exception 'Falta el teléfono'; end if;

  -- Primero el nombre idéntico: PEÑA y PENA pueden ser dos.
  if empresa is null then
    select public.empresa_vigente(id) into empresa from public.empresas
      where public.nombre_simple(nombre) = public.nombre_simple(nombre_empresa)
      order by upper(btrim(nombre)) <> nombre_empresa, unida_a is not null limit 1;
  end if;
  if empresa is null then
    insert into public.empresas (nombre) values (nombre_empresa) returning id into empresa;
  end if;
  update public.empresas set iva_usual = (datos ->> 'con_iva')::boolean where id = empresa;

  if obra is null and nombre_obra is not null then
    select id into obra from public.obras
      where empresa_id = empresa and public.nombre_simple(nombre) = public.nombre_simple(nombre_obra)
      order by upper(btrim(nombre)) <> nombre_obra, unida_a is not null limit 1;
    if obra is null then
      insert into public.obras (empresa_id, nombre) values (empresa, nombre_obra) returning id into obra;
    end if;
  end if;

  if contacto is null then
    select id into contacto from public.contactos
      where empresa_id = empresa and public.nombre_simple(nombre) = public.nombre_simple(nombre_contacto)
      order by upper(btrim(nombre)) <> nombre_contacto, unida_a is not null limit 1;
  end if;
  if contacto is null then
    insert into public.contactos (empresa_id, nombre) values (empresa, nombre_contacto)
      returning id into contacto;
  end if;
  -- Dejar el correo vacío no borra el que ya se tenía, igual que hoy.
  update public.contactos set correo = coalesce(correo_nuevo, correo), telefono = telefono_nuevo
    where id = contacto;
  if obra is not null then
    insert into public.obra_contactos (obra_id, contacto_id) values (obra, contacto)
      on conflict (obra_id, contacto_id) do update set quitado_en = null;
  end if;
end $$;

-- Los renglones, el descuento y el IVA de una versión. "partida" es la que ya tenía en el folio.
create function guardar_renglones(de_folio uuid, version uuid, datos jsonb, huella_nueva text) returns void
language plpgsql set search_path = '' as $$
declare
  partida uuid;
  producto uuid;
  precio numeric;
  renglon record;
begin
  if not jsonb_path_exists(datos, '$.partidas[*] ? (@.producto_id != null || @.nombre != null)') then
    raise exception 'Falta un producto';
  end if;

  insert into public.version_precios (version_id, con_iva, descuento_tipo, descuento, huella)
    values (version, (datos ->> 'con_iva')::boolean, datos ->> 'descuento_tipo',
      (datos ->> 'descuento')::numeric, huella_nueva);

  for renglon in
    select orden, (p ->> 'partida')::uuid as partida, (p ->> 'producto_id')::uuid as producto_id,
      public.nombre_limpio(p ->> 'nombre') as nombre, p ->> 'nota' as nota, (p ->> 'cantidad')::numeric as cantidad, (p ->> 'unitario')::numeric as unitario
    from jsonb_array_elements(datos -> 'partidas') with ordinality x (p, orden)
  loop
    partida := renglon.partida;
    producto := renglon.producto_id;
    if partida is not null then -- La misma de otra versión: sigue siendo el mismo producto o la misma nota.
      select r.producto_id, r.nota into producto, renglon.nota from public.version_partidas r
        where r.partida_id = partida and r.folio_id = de_folio limit 1;
      if not found then raise exception 'Un producto no es de este folio'; end if;
    elsif producto is null and renglon.nombre is not null then
      select id into producto from public.productos
        where public.nombre_simple(descripcion) = public.nombre_simple(renglon.nombre)
        order by upper(btrim(descripcion)) <> renglon.nombre, unida_a is not null limit 1;
      if producto is null then
        insert into public.productos (descripcion) values (renglon.nombre) returning id into producto;
      end if;
    end if;

    if partida is null then
      insert into public.partidas (folio_id) values (de_folio) returning id into partida;
    end if;
    insert into public.version_partidas (folio_id, version_id, partida_id, orden, producto_id, nota, cantidad)
      values (de_folio, version, partida, renglon.orden, producto, renglon.nota, renglon.cantidad);
    continue when renglon.unitario is null;
    if producto is null then raise exception 'Una nota no lleva precio'; end if;
    insert into public.partida_precios (version_id, partida_id, unitario)
      values (version, partida, renglon.unitario);

    -- Un precio distinto actualiza el catálogo; cero es un regalo, no el precio nuevo. El que ya tenía en
    -- otra versión tampoco es nuevo.
    continue when exists (select from public.partida_precios o
      where o.partida_id = partida and o.version_id <> version and o.unitario = renglon.unitario);
    select unitario into precio from public.precios_producto
      where producto_id = producto order by creado_en desc limit 1;
    if renglon.unitario > 0 and precio is distinct from renglon.unitario then
      -- La hora real, no la de la operación: el mismo producto puede venir dos veces.
      insert into public.precios_producto (producto_id, unitario, creado_en)
        values (producto, renglon.unitario, clock_timestamp());
    end if;
  end loop;
end $$;

-- Igual que antes, con lo que comparte con guardar_version().
create or replace function guardar_cotizacion(clave uuid, datos jsonb) returns text
language plpgsql security definer set search_path = '' as $$
declare
  -- Sin los id del cliente: al reabrir la app pueden faltar, y es la misma cotización.
  huella_nueva text := md5((datos #- '{empresa,id}' #- '{obra,id}' #- '{contacto,id}')::text);
  huella_anterior text;
  folio_guardado text;
  cliente record;
  version uuid := gen_random_uuid();
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para cotizar' using errcode = '42501';
  end if;
  perform pg_advisory_xact_lock(hashtext('guardar_cotizacion')); -- Una a la vez: ni folios ni nombres se repiten.

  select f.folio, vp.huella into folio_guardado, huella_anterior
    from public.folios f
    join public.versiones v on v.folio_id = f.id and v.numero = 1
    join public.version_precios vp on vp.version_id = v.id
    where f.id = clave;
  if huella_anterior = huella_nueva then return folio_guardado; end if;
  if folio_guardado is not null then
    raise exception 'Ya se había generado como %, sin tus últimos cambios', folio_guardado
      using errcode = 'SIC01';
  end if;

  select * into cliente from public.resolver_cliente(datos);
  insert into public.folios (id, numero, version_vigente_id)
    values (clave, coalesce((select a.numero from public.folios_apartados a where a.clave = guardar_cotizacion.clave),
      public.siguiente_numero()), version)
    returning folio into folio_guardado;
  insert into public.versiones (id, folio_id, numero, empresa_id, obra_id, contacto_id)
    values (version, clave, 1, cliente.empresa, cliente.obra, cliente.contacto);
  perform public.guardar_renglones(clave, version, datos, huella_nueva);
  return folio_guardado;
end $$;

-- Lo entregado que se cobra, y su precio. Sin cantidad, se entregó completo sin saber cuántas piezas.
create function entregado_fijo(de_folio uuid)
returns table (partida_id uuid, descripcion text, cantidad numeric, unitario numeric)
language sql stable set search_path = '' as $$
  select p.partida_id, p.descripcion,
    -- Entregada sin cantidad y ya fuera de la versión en uso: sigue sin cantidad.
    case when p.pedido = 0 then nullif(p.entregado, 0) when p.pedido > 0 then least(p.entregado, p.pedido) end,
    public.precio_de_partida(p.partida_id)
  from public.partidas_estado p where p.folio_id = de_folio and p.con_entrega
$$;

-- Lo entregado que esa versión quitaría, bajaría o cobraría distinto. Nulo si nada. Lo que no tenía precio
-- sí lo puede recibir.
create function cambia_lo_entregado(de_folio uuid, version uuid) returns text
language sql stable set search_path = '' as $$
  select string_agg(e.descripcion, ', ' order by e.descripcion)
  from public.entregado_fijo(de_folio) e
  left join public.version_partidas r on r.version_id = version and r.partida_id = e.partida_id
  left join public.partida_precios pp on pp.version_id = version and pp.partida_id = e.partida_id
  where r.partida_id is null
    or not coalesce(case when e.cantidad is null then r.cantidad is null else r.cantidad >= e.cantidad end, false)
    or (e.unitario is not null and pp.unitario is distinct from e.unitario)
$$;

-- Lo que se ve al empezar a modificar: si otra persona cambia la versión, cancela, reactiva o completa un
-- precio, es otra.
create function marca_de_folio(de_folio uuid) returns text
language sql stable set search_path = '' as $$
  select md5(concat_ws(' ', f.version_vigente_id, (select string_agg(c.id::text, ' ' order by c.id)
    from public.cancelaciones c where c.version_id = f.version_vigente_id and c.reactivada_en is null),
    (select count(*) from public.partida_precios p where p.version_id = f.version_vigente_id)))
  from public.folios f where f.id = de_folio
$$;

-- El final ya no vale si cambió la versión: su nombre la lleva, salvo la 1, que conserva los ya creados.
create or replace function ruta_final(folio text) returns text
language sql stable set search_path = '' as $$
  select f.folio || '/final-' || left(md5(case when v.numero > 1 then v.numero || ':' else '' end
    || string_agg(p.partida_id || ':' || coalesce(trim_scale(
    case when p.pedido = 0 then p.entregado when p.pedido > 0 then least(p.entregado, p.pedido) end)::text, ''),
    ',' order by p.partida_id)), 8) || '.pdf'
  from public.folios f join public.versiones v on v.id = f.version_vigente_id
  join public.partidas_estado p on p.folio_id = f.id
  where f.folio = $1 and p.con_entrega
  group by f.folio, v.numero
$$;

-- Lo que hacía pedir_final() con cada folio; también al cambiar de versión.
create function revisar_final(de_folio uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  -- La dirección de este servidor, de la sesión de quien guarda. Una carga directa, como la de los datos
  -- de hoy, no trae sesión y no crea finales.
  este text := substring(auth.jwt() ->> 'iss' from '^(https?://.+)/auth/v1$');
begin
  -- Al cotizar se guardan precios uno por uno: sin entregas no hay nada que revisar.
  if este is null or not exists (select from public.entregas where folio_id = de_folio) then return; end if;
  -- Aunque falte un precio para hacer el nuevo, el anterior ya no vale.
  update public.finales q set hecho = null from public.folios f
    where q.folio_id = de_folio and f.id = de_folio and q.hecho <> public.ruta_final(f.folio);
  if not public.listo_para_final(de_folio) then return; end if;
  insert into public.finales (folio_id, servidor) values (de_folio, este)
    on conflict (folio_id) do update set intentos = 0;
  perform public.llamar_final(de_folio);
end $$;
create or replace function pedir_final() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform public.revisar_final(x.folio_id) from (
    select distinct p.folio_id from nuevas n join public.partidas p on p.id = n.partida_id) x;
  return null;
end $$;

-- Lo que se captura al modificar: las piezas vigentes, con lo entregado aparte. "cantidad" es lo que falta.
create function folio_por_modificar(folio_pedido text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare datos jsonb;
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para modificar folios' using errcode = '42501';
  end if;
  select jsonb_build_object(
    'folio', f.folio, 'marca', public.marca_de_folio(f.id),
    'version', (select max(numero) + 1 from public.versiones where folio_id = f.id),
    'empresa', jsonb_build_object('id', e.id, 'nombre', e.nombre),
    'obra', case when o.id is not null then jsonb_build_object('id', o.id, 'nombre', o.nombre) end,
    'contacto', jsonb_build_object('id', c.id, 'nombre', coalesce(c.nombre, ''),
      'telefono', coalesce(c.telefono, ''), 'correo', coalesce(c.correo, '')),
    'con_iva', vp.con_iva, 'descuento_tipo', vp.descuento_tipo, 'descuento', vp.descuento,
    'partidas', (
      select jsonb_agg(jsonb_build_object(
        'partida', x.partida_id, 'producto_id', x.producto_id, 'nombre', x.nombre, 'nota', x.nota,
        'cantidad', x.cantidad, 'unitario', x.unitario,
        'con_entrega', x.con_entrega, 'entregado', x.entregado
      ) order by x.fuera, x.orden)
      from (
        select p.pedido is not distinct from 0 as fuera, p.orden, p.partida_id, p.producto_id,
          p.descripcion as nombre, null as nota, p.con_entrega, n.cantidad as entregado,
          p.pedido - p.cancelado - coalesce(n.cantidad, 0) as cantidad,
          public.precio_de_partida(p.partida_id) as unitario
        from public.partidas_estado p left join public.entregado_fijo(f.id) n using (partida_id)
        where p.folio_id = f.id and (p.con_entrega or p.pendiente)
        union all
        select false, r.orden, r.partida_id, null, null, r.nota, false, null, null, null
        from public.version_partidas r where r.version_id = v.id and r.nota is not null
      ) x)
  ) into datos
  from public.folios f
  join public.versiones v on v.id = f.version_vigente_id
  join public.version_precios vp on vp.version_id = v.id
  join public.empresas e on e.id = v.empresa_id
  left join public.obras o on o.id = v.obra_id
  left join public.contactos c on c.id = v.contacto_id
  where f.folio = folio_pedido;
  if datos is null then raise exception 'No existe el folio'; end if;
  perform public.sin_cancelar(folio_pedido);
  return datos;
end $$;

create function sin_cancelar(folio_pedido text) returns void
language plpgsql stable set search_path = '' as $$
begin
  if (select estatus from public.folios_estado where folio = folio_pedido) = 'Cancelado' then
    raise exception 'El folio está cancelado. Reactívalo primero.';
  end if;
end $$;

-- Guarda otra versión y la deja en uso. "clave" la crea la app una vez: reenviarla no la repite. En cada
-- partida, "cantidad" es el total: lo entregado más lo que falta. Regresa su número.
create function guardar_version(folio_pedido text, clave uuid, marca text, datos jsonb) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  huella_nueva text := md5((datos #- '{empresa,id}' #- '{obra,id}' #- '{contacto,id}')::text);
  anterior record;
  de_folio uuid;
  cliente record;
  nuevo integer;
  mal text;
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para modificar folios' using errcode = '42501';
  end if;
  perform pg_advisory_xact_lock(hashtext('guardar_cotizacion')); -- Aquí también nacen nombres.
  select id into de_folio from public.folios where folio = folio_pedido for update; -- Uno a la vez por folio.
  if de_folio is null then raise exception 'No existe el folio'; end if;

  select v.numero, v.folio_id, vp.huella into anterior
    from public.versiones v join public.version_precios vp on vp.version_id = v.id where v.id = clave;
  if found then
    if anterior.folio_id = de_folio and anterior.huella = huella_nueva then return anterior.numero; end if;
    raise exception 'Ya se había guardado como versión %, sin tus últimos cambios. Vuelve a abrir el folio.', anterior.numero;
  end if;
  perform public.sin_cancelar(folio_pedido);
  if public.marca_de_folio(de_folio) is distinct from marca then
    raise exception 'El folio cambió mientras lo modificabas. Vuelve a abrirlo.';
  end if;

  select * into cliente from public.resolver_cliente(datos);
  if exists (select from public.entregado_fijo(de_folio)) and public.empresa_vigente(cliente.empresa) <> (
      select public.empresa_vigente(v.empresa_id) from public.folios f
      join public.versiones v on v.id = f.version_vigente_id where f.id = de_folio) then
    raise exception 'Con entregas, la empresa no cambia';
  end if;
  insert into public.versiones (id, folio_id, numero, empresa_id, obra_id, contacto_id)
    select clave, de_folio, max(numero) + 1, cliente.empresa, cliente.obra, cliente.contacto
    from public.versiones where folio_id = de_folio returning numero into nuevo;
  perform public.guardar_renglones(de_folio, clave, datos, huella_nueva);

  mal := public.cambia_lo_entregado(de_folio, clave);
  if mal is not null then
    raise exception 'Ya se entregó y no puede cambiar: %', mal;
  end if;
  update public.folios set version_vigente_id = clave where id = de_folio;
  perform public.revisar_final(de_folio);
  return nuevo;
end $$;

-- "Usar esta": deja en uso otra versión. "vigente" es la que se veía: si ya es otra, no se pisa.
create function usar_version(folio_pedido text, version uuid, vigente uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  f public.folios;
  numero integer;
  mal text;
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para cambiar de versión' using errcode = '42501';
  end if;
  select * into f from public.folios where folio = folio_pedido for update; -- Uno a la vez por folio.
  if f.id is null then raise exception 'No existe el folio'; end if;
  select v.numero into numero from public.versiones v where v.id = version and v.folio_id = f.id;
  if numero is null then raise exception 'Esa versión no es de este folio'; end if;
  if f.version_vigente_id = version then return; end if;
  if f.version_vigente_id is distinct from vigente then
    raise exception '%: la versión en uso ya era otra. Revisa y vuelve a intentar.', folio_pedido;
  end if;
  perform public.sin_cancelar(folio_pedido);
  mal := public.cambia_lo_entregado(f.id, version);
  if mal is not null then
    raise exception 'La versión % cambia algo ya entregado: %', numero, mal;
  end if;
  update public.folios set version_vigente_id = version where id = f.id;
  perform public.revisar_final(f.id);
end $$;

-- Igual que antes, pero de los finales solo manda el vigente.
create or replace function consultar_folio(folio_pedido text) returns jsonb
language plpgsql stable set search_path = '' as $$
declare datos jsonb;
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para ver folios' using errcode = '42501';
  end if;
  select jsonb_build_object(
    'folio', f.folio,
    'estatus', (select estatus from public.folios_estado where folio_id = f.id),
    'productos', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'nombre', p.descripcion, 'pedido', p.pedido, 'entregado', p.entregado, 'cancelado', p.cancelado,
        'estatus', case when p.pendiente and p.con_entrega then 'En parte' when p.pendiente then 'Pendiente'
          when p.con_entrega then 'Entregado' else 'Cancelado' end,
        'falta_precio', p.partida_id in (select public.partidas_sin_precio(f.id))
      ) order by p.pedido is not distinct from 0, p.orden), '[]')
      from public.partidas_estado p where p.folio_id = f.id),
    'versiones', (
      select jsonb_agg(jsonb_build_object(
        'clave', v.id, 'numero', v.numero, 'fecha', public.fecha_corta(v.creado_en),
        'vigente', v.id = f.version_vigente_id,
        'empresa', jsonb_build_object('id', e.id, 'nombre', e.nombre),
        'obra', case when o.id is not null then jsonb_build_object('id', o.id, 'nombre', o.nombre) end,
        'contacto', jsonb_build_object('id', c.id, 'nombre', coalesce(c.nombre, ''),
          'telefono', coalesce(c.telefono, ''), 'correo', coalesce(c.correo, '')),
        'con_iva', vp.con_iva, 'descuento_tipo', vp.descuento_tipo, 'descuento', vp.descuento,
        'partidas', (
          select coalesce(jsonb_agg(jsonb_build_object(
            'producto_id', r.producto_id, 'nombre', pr.descripcion, 'nota', r.nota, 'cantidad', r.cantidad,
            'unitario', pp.unitario,
            'costo', (select unitario_sin_iva from public.costos where partida_id = r.partida_id
              order by registrado_en desc nulls last limit 1)
          ) order by r.orden), '[]')
          from public.version_partidas r
          left join public.productos pr on pr.id = r.producto_id
          left join public.partida_precios pp using (version_id, partida_id)
          where r.version_id = v.id)
      ) order by v.numero desc)
      from public.versiones v
      join public.version_precios vp on vp.version_id = v.id
      join public.empresas e on e.id = v.empresa_id
      left join public.obras o on o.id = v.obra_id
      left join public.contactos c on c.id = v.contacto_id
      where v.folio_id = f.id),
    'entregas', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id', n.id, 'fecha', public.fecha_corta(n.entregada_en),
        'hora', to_char(n.entregada_en at time zone 'America/Mexico_City', 'HH24:MI'),
        'recibe', n.recibe, 'telefono', n.telefono, 'comentarios', n.comentarios,
        'productos', (
          select coalesce(jsonb_agg(jsonb_build_object('nombre', p.descripcion, 'cantidad', ep.cantidad)
            order by p.orden), '[]')
          from public.entrega_partidas ep join public.partidas_estado p using (partida_id)
          where ep.entrega_id = n.id)
      ) order by n.entregada_en nulls first, n.recibida_en), '[]')
      from public.entregas n where n.folio_id = f.id),
    -- La firma y las fotos ya van dentro del comprobante.
    'archivos', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'tipo', a.tipo, 'ruta', a.ruta, 'fecha', public.fecha_corta(a.creado_en),
        'version', v.numero, 'entrega', a.entrega_id
      ) order by a.creado_en), '[]')
      from public.archivos a left join public.versiones v on v.id = a.version_id
      where a.folio_id = f.id and a.tipo in ('cotizacion', 'comprobante', 'final')
        -- De los finales, solo el de lo vigente.
        and (a.tipo <> 'final' or not exists (select from public.finales q where q.folio_id = f.id and q.hecho is distinct from a.ruta)))
  ) into datos
  from public.folios f where f.folio = folio_pedido;
  if datos is null then raise exception 'No existe el folio %', folio_pedido using errcode = 'P0002'; end if;
  return datos;
end $$;

-- Lo de otra versión ya no está en juego: reactivarlo no regresaría nada.
create or replace function reactivar(folio_pedido text, clave_pedida uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare f public.folios;
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para reactivar' using errcode = '42501';
  end if;
  select * into f from public.folios where folio = folio_pedido for update; -- Uno a la vez por folio.
  if not exists (select from public.cancelaciones where folio_id = f.id and clave = clave_pedida) then
    raise exception 'No existe esa cancelación';
  end if;
  if not exists (select from public.cancelaciones
      where folio_id = f.id and clave = clave_pedida and version_id = f.version_vigente_id) then
    raise exception 'Se canceló en otra versión de %. Modifica el folio para regresar los productos.', folio_pedido;
  end if;
  update public.cancelaciones set reactivada_en = now(), reactivada_por = auth.uid()
    where folio_id = f.id and clave = clave_pedida and reactivada_en is null;
end $$;

-- Igual que antes, pero se puede pedir una versión: la que está en uso pudo cambiar mientras tanto.
drop function datos_cotizacion(text);
create function datos_cotizacion(folio_pedido text, version_pedida integer default null) returns jsonb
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
  join public.versiones v on v.folio_id = f.id
    and case when version_pedida is null then v.id = f.version_vigente_id else v.numero = version_pedida end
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
revoke execute on function datos_cotizacion(text, integer) from public, anon, authenticated;
grant execute on function datos_cotizacion(text, integer) to authenticated;

revoke execute on function resolver_cliente(jsonb), guardar_renglones(uuid, uuid, jsonb, text), entregado_fijo(uuid),
  cambia_lo_entregado(uuid, uuid), marca_de_folio(uuid), revisar_final(uuid), folio_por_modificar(text), sin_cancelar(text),
  guardar_version(text, uuid, text, jsonb), usar_version(text, uuid, uuid) from public, anon, authenticated;
grant execute on function folio_por_modificar(text),
  guardar_version(text, uuid, text, jsonb), usar_version(text, uuid, uuid) to authenticated;
