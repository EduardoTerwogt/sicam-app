-- Unir repetidos (#17): empresas, obras, contactos y productos. Nada se borra ni se copia: el repetido
-- apunta al que queda, y quitar ese enlace devuelve a cada uno lo suyo. Solo acceso total.

create index on empresas (unida_a) where unida_a is not null;
create index on obras (unida_a) where unida_a is not null;
create index on contactos (unida_a) where unida_a is not null;
create index on productos (unida_a) where unida_a is not null;

-- El que queda después de unir; él mismo si no está unido.
create function vigente(tabla text, cual uuid) returns uuid
language plpgsql stable set search_path = '' as $$
declare sigue uuid;
begin
  loop
    execute format('select unida_a from public.%I where id = $1', tabla) into sigue using cual;
    if sigue is null then return cual; end if;
    cual := sigue;
  end loop;
end $$;

-- Él y todos sus repetidos.
create function unidos(tabla text, cual uuid) returns setof uuid
language plpgsql stable rows 3 set search_path = '' as $$
begin
  return query execute format('with recursive u as (
    select $1 as id union select t.id from public.%I t join u on t.unida_a = u.id) select id from u', tabla) using cual;
end $$;

create or replace function revisar_cliente() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  de_obra uuid := (select public.vigente('empresas', empresa_id) from public.obras where id = new.obra_id);
  de_contacto uuid := (select public.vigente('empresas', empresa_id) from public.contactos where id = new.contacto_id);
  de_version uuid;
begin
  if tg_table_name = 'versiones' then
    de_version := public.vigente('empresas', new.empresa_id);
  end if;
  if de_obra <> de_contacto or de_obra <> de_version or de_contacto <> de_version then
    raise exception 'La obra y el contacto deben ser de la misma empresa' using errcode = '23514';
  end if;
  return new;
end $$;
drop function empresa_vigente(uuid); -- Queda "vigente", que sirve para todos.

-- Los demás equipos con acceso total se enteran.
do $$
declare t text;
begin
  foreach t in array array['empresas', 'obras', 'contactos', 'productos'] loop
    execute format('create constraint trigger avisar_de_union after update on public.%I
      deferrable initially deferred for each row when (old.unida_a is distinct from new.unida_a)
      execute function public.al_cambiar_venta()', t);
  end loop;
end $$;

-- "tabla" es empresas, obras, contactos o productos. Repetir el envío no cambia nada.
create function unir(tabla text, queda uuid, repetidos uuid[]) returns void
language plpgsql security definer set search_path = '' as $$
declare bien boolean;
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para unir' using errcode = '42501';
  end if;
  if (tabla in ('empresas', 'obras', 'contactos', 'productos')) is not true then raise exception 'No existe ese dato'; end if;
  if cardinality(repetidos) > 0 is not true then raise exception 'Elige los repetidos'; end if;
  perform pg_advisory_xact_lock(hashtext('guardar_cotizacion')); -- Ahí se usan.
  execute format('select count(*) = 1 from public.%I where id = $1 and unida_a is null and id <> all ($2)', tabla)
    into bien using queda, repetidos;
  if bien then
    execute format('select count(*) = cardinality($2) from public.%I where id = any ($2) and (unida_a is null or unida_a = $1)', tabla)
      into bien using queda, repetidos;
  end if;
  if not bien then raise exception 'Otra persona ya cambió estos datos'; end if;
  if tabla in ('obras', 'contactos') then
    execute format('select count(distinct public.vigente(''empresas'', empresa_id)) = 1 from public.%I
      where id = $1 or id = any ($2)', tabla) into bien using queda, repetidos;
    if not bien then raise exception 'Deben ser de la misma empresa'; end if;
  end if;
  execute format('update public.%I set unida_a = $1 where id = any ($2) and unida_a is null', tabla) using queda, repetidos;
end $$;

-- Repetir el envío no cambia nada.
create function separar(tabla text, cuales uuid[]) returns void
language plpgsql security definer set search_path = '' as $$
declare t text;
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para separar' using errcode = '42501';
  end if;
  if (tabla in ('empresas', 'obras', 'contactos', 'productos')) is not true then raise exception 'No existe ese dato'; end if;
  perform pg_advisory_xact_lock(hashtext('guardar_cotizacion'));
  execute format('update public.%I set unida_a = null where id = any ($1) and unida_a is not null', tabla) using cuales;
  if tabla = 'empresas' then
    -- Sus obras y contactos unidos a los de la otra también se separan: ya no son de la misma.
    foreach t in array array['obras', 'contactos'] loop
      execute format('update public.%1$I u set unida_a = null from public.%1$I q where q.id = u.unida_a
        and public.vigente(''empresas'', u.empresa_id) <> public.vigente(''empresas'', q.empresa_id)', t);
    end loop;
  end if;
end $$;

-- Igual que antes, pero guardan siempre en el que quedó.
create or replace function resolver_cliente(datos jsonb, out empresa uuid, out obra uuid, out contacto uuid)
language plpgsql set search_path = '' as $$
declare
  nombre_empresa text := public.nombre_limpio(datos #>> '{empresa,nombre}');
  nombre_obra text := public.nombre_limpio(datos #>> '{obra,nombre}');
  nombre_contacto text := public.nombre_limpio(datos #>> '{contacto,nombre}');
  correo_nuevo text := nullif(btrim(datos #>> '{contacto,correo}'), '');
  telefono_nuevo text := nullif(btrim(datos #>> '{contacto,telefono}'), '');
begin
  empresa := public.vigente('empresas', (datos #>> '{empresa,id}')::uuid);
  obra := public.vigente('obras', (datos #>> '{obra,id}')::uuid);
  contacto := public.vigente('contactos', (datos #>> '{contacto,id}')::uuid);
  if empresa is null and nombre_empresa is null then raise exception 'Falta la empresa'; end if;
  if contacto is null and nombre_contacto is null then raise exception 'Falta el contacto'; end if;
  if telefono_nuevo is null then raise exception 'Falta el teléfono'; end if;

  -- Primero el nombre idéntico: PEÑA y PENA pueden ser dos.
  if empresa is null then
    select public.vigente('empresas', id) into empresa from public.empresas
      where public.nombre_simple(nombre) = public.nombre_simple(nombre_empresa)
      order by upper(btrim(nombre)) <> nombre_empresa, unida_a is not null limit 1;
  end if;
  if empresa is null then
    insert into public.empresas (nombre) values (nombre_empresa) returning id into empresa;
  end if;
  update public.empresas set iva_usual = (datos ->> 'con_iva')::boolean where id = empresa;

  -- Si los separaron mientras se cotizaba, la obra y el contacto ya son de otra empresa: se buscan por nombre.
  if nombre_obra is not null and not exists (select from public.obras
    where id = obra and empresa_id = any (array(select public.unidos('empresas', empresa)))) then
    obra := null;
  end if;
  if nombre_contacto is not null and not exists (select from public.contactos
    where id = contacto and empresa_id = any (array(select public.unidos('empresas', empresa)))) then
    contacto := null;
  end if;

  if obra is null and nombre_obra is not null then
    select public.vigente('obras', id) into obra from public.obras
      where empresa_id = any (array(select public.unidos('empresas', empresa)))
        and public.nombre_simple(nombre) = public.nombre_simple(nombre_obra)
      order by upper(btrim(nombre)) <> nombre_obra, unida_a is not null limit 1;
    if obra is null then
      insert into public.obras (empresa_id, nombre) values (empresa, nombre_obra) returning id into obra;
    end if;
  end if;

  if contacto is null then
    select public.vigente('contactos', id) into contacto from public.contactos
      where empresa_id = any (array(select public.unidos('empresas', empresa)))
        and public.nombre_simple(nombre) = public.nombre_simple(nombre_contacto)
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

create or replace function guardar_renglones(de_folio uuid, version uuid, datos jsonb, huella_nueva text) returns void
language plpgsql set search_path = '' as $$
declare
  partida uuid;
  producto uuid;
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
    producto := public.vigente('productos', renglon.producto_id);
    if partida is not null then -- La misma de otra versión: sigue siendo el mismo producto o la misma nota.
      select r.producto_id, r.nota into producto, renglon.nota from public.version_partidas r
        where r.partida_id = partida and r.folio_id = de_folio limit 1;
      if not found then raise exception 'Un producto no es de este folio'; end if;
    elsif producto is null and renglon.nombre is not null then
      select public.vigente('productos', id) into producto from public.productos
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
    -- El catálogo se actualiza solo (precio_al_catalogo).
    insert into public.partida_precios (version_id, partida_id, unitario)
      values (version, partida, renglon.unitario);
  end loop;
end $$;

create or replace function guardar_version(folio_pedido text, clave uuid, marca text, datos jsonb) returns integer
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
  if exists (select from public.entregado_fijo(de_folio)) and public.vigente('empresas', cliente.empresa) <> (
      select public.vigente('empresas', v.empresa_id) from public.folios f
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

-- Igual que antes; el precio lo pasa al catálogo "precio_al_catalogo".
create or replace function completar_precios(folio_pedido text, precios jsonb) returns void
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
  end loop;
end $$;

-- Igual que antes, en el producto que quedó.
create or replace function precio_al_catalogo() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.precios_producto (producto_id, unitario, creado_en, folio_id)
    -- La hora real, no la de la operación: el mismo producto puede venir dos veces.
    select q.id, new.unitario, clock_timestamp(), r.folio_id
    from public.version_partidas r cross join lateral public.vigente('productos', r.producto_id) q (id)
    where r.version_id = new.version_id and r.partida_id = new.partida_id and new.unitario > 0
      and new.unitario is distinct from (select unitario from public.precios_producto
        where producto_id = q.id order by creado_en desc limit 1)
      and not exists (select from public.partida_precios o
        where o.partida_id = new.partida_id and o.version_id <> new.version_id and o.unitario = new.unitario);
  return null;
end $$;

-- Igual que antes, pero al escribir un repetido ya unido sale el que quedó.
create or replace function buscar_empresas(texto text)
returns table (id uuid, nombre text, obra text, contacto text, igual boolean)
language sql stable set search_path = '' as $$
  with busqueda as materialized (
    select buscadas, public.nombre_simple(texto) as simple from public.palabras(texto) buscadas
    where buscadas <> '{}' or btrim(texto) = '' -- Un signo suelto no trae todo.
  ), parecidas as materialized (
    select x.* from busqueda cross join lateral public.parecidas(buscadas,
      array(select distinct unnest(palabras) from public.empresas)) x
  ), halladas as (
    select x.id, sum(x.valor) as valor, count(*) as cuantas from (
      select e.id, p.lugar, min(p.valor) as valor
      from public.empresas e cross join lateral unnest(e.palabras) w (palabra) join parecidas p using (palabra)
      group by e.id, p.lugar
    ) x group by x.id
  ), todas as (
    select case when e.unida_a is null then e.id else public.vigente('empresas', e.id) end as id, e.nombre, ultima.creado_en,
      -- Solo si todas sus palabras son iguales hace falta comparar el nombre.
      h.valor = 0 and public.nombre_simple(e.nombre) = simple is true as igual,
      h.valor + 10 * (cardinality(buscadas) - h.cuantas) as valor
    from busqueda cross join public.empresas e
    left join halladas h on h.id = e.id
    left join lateral (
      select v.creado_en from public.versiones v where v.empresa_id = e.id order by v.creado_en desc limit 1
    ) ultima on true
    where buscadas = '{}' or h.cuantas * 2 >= least(cardinality(buscadas), cardinality(e.palabras))
  ), elegidas as materialized (
    select * from (
      -- Una repetida ya unida muestra la que quedó, una vez.
      select distinct on (t.id) t.id, t.igual, t.valor, t.nombre, max(t.creado_en) over (partition by t.id) as creado_en
      from todas t order by t.id, t.igual desc, t.valor
    ) x
    order by igual desc, valor, creado_en desc nulls last, nombre limit 20
  )
  select e.id, e.nombre, o.nombre, c.nombre, x.igual
  from elegidas x join public.empresas e using (id)
  left join lateral (
    select v.obra_id, v.contacto_id from public.versiones v
    where v.empresa_id = any (array(select public.unidos('empresas', e.id))) order by v.creado_en desc limit 1
  ) ultima on true
  -- Con "select", "vigente" se calcula una vez y no por cada renglón.
  left join lateral (select o.nombre from public.obras o where o.id = (select public.vigente('obras', ultima.obra_id))) o on true
  left join lateral (select c.nombre from public.contactos c where c.id = (select public.vigente('contactos', ultima.contacto_id))) c on true
  order by x.igual desc, x.valor, x.creado_en desc nulls last, x.nombre
$$;

create or replace function buscar_productos(texto text)
returns table (id uuid, nombre text, unitario numeric, igual boolean)
language sql stable set search_path = '' as $$
  with busqueda as materialized (
    select buscadas, public.nombre_simple(texto) as simple from public.palabras(texto) buscadas
    where buscadas <> '{}' or btrim(texto) = '' -- Un signo suelto no trae todo.
  ), parecidas as materialized (
    select x.* from busqueda cross join lateral public.parecidas(buscadas,
      array(select distinct unnest(palabras) from public.productos)) x
  ), hallados as (
    select x.id, sum(x.valor) as valor, count(*) as cuantas from (
      select p.id, s.lugar, min(s.valor) as valor
      from public.productos p cross join lateral unnest(p.palabras) w (palabra) join parecidas s using (palabra)
      group by p.id, s.lugar
    ) x group by x.id
  ), cotizados as (
    select producto_id, count(distinct folio_id) as folios from public.version_partidas group by producto_id
  ), todos as (
    select case when p.unida_a is null then p.id else public.vigente('productos', p.id) end as id, p.descripcion,
      h.valor = 0 and public.nombre_simple(p.descripcion) = simple is true as igual,
      h.valor + 10 * (cardinality(buscadas) - h.cuantas) as valor, coalesce(c.folios, 0) as folios
    from busqueda cross join public.productos p
    left join hallados h on h.id = p.id
    left join cotizados c on c.producto_id = p.id
    where buscadas = '{}' or h.cuantas * 2 >= least(cardinality(buscadas), cardinality(p.palabras))
  ), elegidos as materialized (
    select * from (
      -- Un repetido ya unido muestra el que quedó, una vez.
      select distinct on (t.id) t.id, t.igual, t.valor, t.descripcion, sum(t.folios) over (partition by t.id) as folios
      from todos t order by t.id, t.igual desc, t.valor
    ) x
    order by igual desc, valor, folios desc, descripcion limit 20
  )
  select p.id, p.descripcion, (
      select pp.unitario from public.precios_producto pp
      where pp.producto_id = p.id order by pp.creado_en desc limit 1
    ), e.igual
  from elegidos e join public.productos p using (id) order by e.igual desc, e.valor, e.folios desc, e.descripcion
$$;

-- Los catálogos, contando los repetidos de cada uno.
create or replace function catalogo_productos(texto text, cuantos integer default 100)
returns table (id uuid, nombre text, unitario numeric, cotizacion text, folio_de_venta text, venta text, cambio text)
language plpgsql stable set search_path = '' as $$
declare
  buscadas text[] := public.palabras(texto);
  -- El que quedó de cada unido.
  quedan jsonb := (select jsonb_object_agg(p.id, public.vigente('productos', p.id)) from public.productos p where p.unida_a is not null);
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para ver productos' using errcode = '42501';
  end if;
  if buscadas = '{}' and btrim(texto) <> '' then return; end if; -- Un signo suelto no trae todo.
  return query
  with parecidas as materialized (
    select * from public.parecidas(buscadas, array(select distinct unnest(p.palabras) from public.productos p))
  ), elegidos as materialized (
    select p.id, p.descripcion, h.valor
    from public.productos p
    left join (
      select distinct on (1) coalesce((quedan ->> x.id::text)::uuid, x.id) as id, sum(x.valor) as valor from (
        select q.id, s.lugar, min(s.valor) as valor
        from public.productos q cross join lateral unnest(q.palabras) w (palabra) join parecidas s using (palabra)
        group by q.id, s.lugar
      ) x group by x.id having count(*) = cardinality(buscadas) order by 1, 2
    ) h on h.id = p.id
    where p.unida_a is null and (buscadas = '{}' or h.id is not null)
    order by h.valor, p.descripcion limit cuantos
  )
  select e.id, e.descripcion, pp.unitario, public.fecha_corta(c.creado_en), v.folio,
    public.fecha_corta(v.entregada_en), public.fecha_corta(pp.creado_en)
  from elegidos e
  left join lateral (select x.unitario, x.creado_en from public.precios_producto x
    where x.producto_id = e.id order by x.creado_en desc limit 1) pp on true
  left join lateral (select max(ve.creado_en) as creado_en
    from public.version_partidas r join public.versiones ve on ve.id = r.version_id
    where r.producto_id = any (array(select public.unidos('productos', e.id)))) c on true
  left join lateral public.ultima_venta(e.id) v on true
  order by e.valor, e.descripcion;
end $$;

create or replace function ultima_venta(producto uuid) returns table (folio text, entregada_en timestamptz)
language sql stable set search_path = '' as $$
  select f.folio, n.entregada_en
  from public.version_partidas r
  join public.entrega_partidas ep on ep.partida_id = r.partida_id and ep.cantidad is distinct from 0
  join public.entregas n on n.id = ep.entrega_id
  join public.folios f on f.id = n.folio_id
  where r.producto_id = any (array(select public.unidos('productos', producto)))
  order by n.entregada_en desc nulls last, f.numero desc limit 1
$$;

create or replace function consultar_producto(cual uuid) returns jsonb
language plpgsql stable set search_path = '' as $$
declare datos jsonb; familia uuid[];
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para ver productos' using errcode = '42501';
  end if;
  cual := public.vigente('productos', cual);
  familia := array(select public.unidos('productos', cual));
  select jsonb_build_object(
    'id', p.id, 'nombre', p.descripcion,
    -- Vale el suyo, no el de sus repetidos.
    'unitario', suyo.unitario, 'cambio', public.fecha_corta(suyo.creado_en),
    'unidos', (select coalesce(jsonb_agg(jsonb_build_object('tabla', 'productos', 'id', u.id, 'nombre', u.descripcion, 'queda', p.id)
      order by u.descripcion), '[]') from public.productos u where u.unida_a = p.id),
    'cotizacion', (select jsonb_build_object('folio', f.folio, 'fecha', public.fecha_corta(v.creado_en))
      from public.version_partidas r join public.versiones v on v.id = r.version_id
      join public.folios f on f.id = r.folio_id
      where r.producto_id = any (familia) order by v.creado_en desc, f.numero desc limit 1),
    'venta', (select jsonb_build_object('folio', v.folio, 'fecha', public.fecha_corta(v.entregada_en))
      from public.ultima_venta(p.id) v),
    'precios', (select coalesce(jsonb_agg(jsonb_build_object(
        'unitario', pp.unitario, 'fecha', public.fecha_corta(pp.creado_en), 'folio', f.folio, 'quien', u.nombre
      ) order by pp.creado_en desc), '[]')
      from (select * from public.precios_producto where producto_id = any (familia) order by creado_en desc limit 100) pp
      left join public.folios f on f.id = pp.folio_id
      left join public.usuarios u on u.id = pp.creado_por),
    'costos', (select coalesce(jsonb_agg(jsonb_build_object(
        'id', c.id, 'folio', f.folio, 'unitario', c.unitario_sin_iva, 'proveedor', pv.nombre,
        'fecha', public.fecha_corta(c.compra), 'cantidad', pe.pedido, 'cancelado', pe.cancelado, 'precio', pr.unitario
      ) order by c.compra desc nulls last, f.numero desc, pe.orden), '[]')
      from (
        select u.*, coalesce((u.comprado_en + time '12:00') at time zone 'America/Mexico_City', u.registrado_en) as compra
        from (select distinct partida_id from public.version_partidas where producto_id = any (familia)) r
        -- Corregir agrega otro: vale el último.
        cross join lateral (select * from public.costos where partida_id = r.partida_id
          order by registrado_en desc nulls last limit 1) u
        where u.unitario_sin_iva is not null -- Un costo deshecho.
        order by compra desc nulls last limit 100
      ) c
      join public.partidas_estado pe on pe.partida_id = c.partida_id
      join public.folios f on f.id = pe.folio_id
      left join public.partida_precios pr on pr.partida_id = c.partida_id and pr.version_id = f.version_vigente_id
      left join public.proveedores pv on pv.id = c.proveedor_id)
  ) into datos
  from public.productos p
  left join lateral (select unitario, creado_en from public.precios_producto
    where producto_id = p.id order by creado_en desc limit 1) suyo on true
  where p.id = cual;
  if datos is null then raise exception 'Ese producto ya no está en el catálogo'; end if;
  return datos;
end $$;

create or replace function catalogo_clientes(texto text, cuantos integer default 100)
returns table (id uuid, nombre text, obras bigint, contactos bigint, folio text, cotizacion text)
language plpgsql stable set search_path = '' as $$
declare
  buscadas text[] := public.palabras(texto);
  -- La que quedó de cada unida. Son pocas: más rápido que buscarla por cada palabra.
  quedan jsonb := (select jsonb_object_agg(e.id, public.vigente('empresas', e.id)) from public.empresas e where e.unida_a is not null);
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para ver clientes' using errcode = '42501';
  end if;
  if buscadas = '{}' and btrim(texto) <> '' then return; end if; -- Un signo suelto no trae todo.
  return query
  with suyas as materialized (
    select distinct coalesce((quedan ->> w.id::text)::uuid, w.id) as id, w.palabra from (
      select e.id, unnest(e.palabras) from public.empresas e
      union all select o.empresa_id, unnest(o.palabras) from public.obras o
      union all select c.empresa_id, unnest(c.palabras) from public.contactos c
    ) w (id, palabra)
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
    (select count(*) from public.obras o where o.empresa_id = any (f.ids) and o.unida_a is null),
    (select count(*) from public.contactos c where c.empresa_id = any (f.ids) and c.unida_a is null),
    u.folio, public.fecha_corta(u.creado_en)
  from elegidas e cross join lateral (select array(select public.unidos('empresas', e.id)) as ids) f
  left join lateral public.ultima_cotizacion(e.id) u on true
  order by e.valor, e.nombre;
end $$;

create or replace function ultima_cotizacion(empresa uuid) returns table (folio text, creado_en timestamptz)
language sql stable set search_path = '' as $$
  select f.folio, v.creado_en from public.versiones v join public.folios f on f.id = v.folio_id
  where v.empresa_id = any (array(select public.unidos('empresas', empresa)))
  order by v.creado_en desc, f.numero desc limit 1
$$;

-- También trae lo que hace falta para cotizar. De un repetido, el que quedó.
create or replace function consultar_cliente(cual uuid) returns jsonb
language plpgsql stable set search_path = '' as $$
declare datos jsonb; familia uuid[];
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para ver clientes' using errcode = '42501';
  end if;
  cual := public.vigente('empresas', cual);
  familia := array(select public.unidos('empresas', cual));
  with sus_obras as materialized (
    select o.*, public.vigente('obras', o.id) as queda from public.obras o where o.empresa_id = any (familia)
  ), sus_contactos as materialized (
    select c.*, public.vigente('contactos', c.id) as queda from public.contactos c where c.empresa_id = any (familia)
  ), juntos as materialized (
    select distinct o.queda as obra, c.queda as contacto
    from public.obra_contactos oc join sus_obras o on o.id = oc.obra_id join sus_contactos c on c.id = oc.contacto_id
    where oc.quitado_en is null
  )
  select jsonb_build_object(
    'id', e.id, 'nombre', e.nombre, 'iva_usual', e.iva_usual,
    'cotizacion', (select jsonb_build_object('folio', u.folio, 'fecha', public.fecha_corta(u.creado_en))
      from public.ultima_cotizacion(e.id) u),
    'ultima', (select jsonb_build_object('obra', o.queda, 'contacto', c.queda) from public.versiones v
      left join sus_obras o on o.id = v.obra_id left join sus_contactos c on c.id = v.contacto_id
      where v.empresa_id = any (familia) order by v.creado_en desc limit 1),
    'obras', (select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'nombre', o.nombre,
        'contactos', array(select contacto from juntos where obra = o.id)) order by o.nombre), '[]')
      from sus_obras o where o.unida_a is null),
    'contactos', (select coalesce(jsonb_agg(jsonb_build_object(
        'id', c.id, 'nombre', c.nombre, 'telefono', c.telefono, 'correo', c.correo,
        'obras', (select string_agg(o.nombre, ', ' order by o.nombre) from juntos j join sus_obras o on o.id = j.obra
          where j.contacto = c.id)
      ) order by c.nombre), '[]')
      from sus_contactos c where c.unida_a is null),
    -- "queda" y "en" son el id y el nombre de a cuál se unió.
    'unidos', (select coalesce(jsonb_agg(to_jsonb(u) order by u.orden, u.nombre), '[]') from (
      select 1 as orden, 'empresas' as tabla, r.id, r.nombre, e.id as queda, null as en from public.empresas r where r.unida_a = e.id
      union all select 2, 'obras', o.id, o.nombre, q.id, q.nombre from sus_obras o join public.obras q on q.id = o.unida_a
      union all select 3, 'contactos', c.id, c.nombre, q.id, q.nombre
        from sus_contactos c join public.contactos q on q.id = c.unida_a
    ) u)
  ) into datos
  from public.empresas e where e.id = cual;
  if datos is null then raise exception 'Ese cliente ya no está en el catálogo'; end if;
  return datos;
end $$;

-- Al corregir un nombre, no se sugiere unir lo que ya está unido.
create function es_de_repetido(tabla text, cual uuid, nombre text) returns boolean
language plpgsql stable set search_path = '' as $$
declare suyo boolean;
begin
  execute format('select exists (select from public.%I where id in (select public.unidos($1, $2)) and id <> $2
    and public.nombre_simple(%I) = public.nombre_simple($3))', tabla,
    case tabla when 'productos' then 'descripcion' else 'nombre' end) into suyo using tabla, cual, nombre;
  return suyo;
end $$;

create or replace function editar_producto(cual uuid, antes jsonb, datos jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  nombre_nuevo text := public.nombre_limpio(datos ->> 'nombre');
  precio_nuevo numeric := (datos ->> 'unitario')::numeric;
  nombre_actual text;
  precio_actual numeric;
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para editar productos' using errcode = '42501';
  end if;
  if nombre_nuevo is null then raise exception 'Falta el nombre'; end if;
  if not (precio_nuevo > 0 and precio_nuevo < 'Infinity') then
    raise exception 'El precio debe ser mayor que cero';
  end if;
  perform pg_advisory_xact_lock(hashtext('guardar_cotizacion')); -- Ahí también nacen nombres y precios.
  select descripcion into nombre_actual from public.productos where id = cual and unida_a is null;
  if nombre_actual is null then raise exception 'Ese producto ya no está en el catálogo'; end if;
  select unitario into precio_actual from public.precios_producto
    where producto_id = cual order by creado_en desc limit 1;

  if nombre_actual = nombre_nuevo and precio_actual is not distinct from precio_nuevo then return; end if;
  if nombre_actual is distinct from antes ->> 'nombre'
      or precio_actual is distinct from (antes ->> 'unitario')::numeric then
    raise exception 'Otra persona ya cambió este producto';
  end if;
  if nombre_nuevo <> nombre_actual and public.es_de_repetido('productos', cual, nombre_nuevo) then
    raise exception 'Ese nombre es de uno de sus repetidos. Sepáralo para usarlo';
  end if;
  if nombre_nuevo <> nombre_actual and exists (select from public.productos where id <> cual
      and public.nombre_simple(descripcion) = public.nombre_simple(nombre_nuevo)) then
    raise exception 'Ya existe ese producto. Usa “Unir repetido”';
  end if;
  update public.productos set descripcion = nombre_nuevo where id = cual and descripcion <> nombre_nuevo;
  if precio_actual is distinct from precio_nuevo then
    insert into public.precios_producto (producto_id, unitario, creado_en) values (cual, precio_nuevo, clock_timestamp());
  end if;
end $$;

-- Tampoco deja el mismo nombre en dos obras o contactos de empresas unidas.
create or replace function editar_cliente(tabla text, cual uuid, antes jsonb, datos jsonb) returns void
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
      repetido := exists (select from public.obras where empresa_id = any (array(select public.unidos('empresas', public.vigente('empresas', suya))))
        and id <> cual and public.nombre_simple(nombre) = public.nombre_simple(nuevo ->> 'nombre'));
    else
      select jsonb_build_object('nombre', nombre, 'telefono', nullif(telefono, ''), 'correo', nullif(correo, '')),
        empresa_id into actual, suya from public.contactos where id = cual and unida_a is null;
      repetido := exists (select from public.contactos where empresa_id = any (array(select public.unidos('empresas', public.vigente('empresas', suya))))
        and id <> cual and public.nombre_simple(nombre) = public.nombre_simple(nuevo ->> 'nombre'));
  end case;
  if actual is null then raise exception 'Ese dato ya no está en el catálogo'; end if;
  if actual = nuevo then return; end if;
  if actual <> previo then raise exception 'Otra persona ya cambió estos datos'; end if;
  repetido := repetido and nuevo ->> 'nombre' <> actual ->> 'nombre';
  if repetido and public.es_de_repetido(tabla, cual, nuevo ->> 'nombre') then
    raise exception 'Ese nombre es de uno de sus repetidos. Sepáralo para usarlo';
  end if;
  if repetido then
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

revoke execute on function vigente(text, uuid), unidos(text, uuid), unir(text, uuid, uuid[]), separar(text, uuid[]),
  es_de_repetido(text, uuid, text) from public, anon, authenticated;
grant execute on function vigente(text, uuid), unidos(text, uuid), unir(text, uuid, uuid[]), separar(text, uuid[])
  to authenticated;
