-- Responder rápido con años de folios (#85). Antes, cada búsqueda calculaba las palabras y el
-- estatus de todos los folios, y cada equipo volvía a bajar el historial completo.

-- Las palabras de cada nombre, ya separadas. "unaccent" con su diccionario fijo no cambia, y por
-- eso puede guardarse.
create or replace function palabras(texto text) returns text[]
language sql immutable set search_path = '' as $$
  select coalesce(array_agg(left(p[1], 60)), '{}')
  from regexp_matches(lower(extensions.unaccent('extensions.unaccent', left(texto, 200))),
    '[0-9]+(?:[./][0-9]+)*|[a-z]+', 'g') p
$$;
create or replace function nombre_simple(nombre text) returns text
language sql immutable set search_path = '' as $$
  select upper(extensions.unaccent('extensions.unaccent', regexp_replace(btrim(nombre), '\s+', ' ', 'g')))
$$;
alter table empresas add column palabras text[] not null generated always as (public.palabras(nombre)) stored;
alter table productos add column palabras text[] not null generated always as (public.palabras(descripcion)) stored;

-- Al guardar se busca cada nombre sin id, y mientras tanto nadie más puede guardar: con índice no
-- importa cuántos productos o clientes haya.
create index on empresas (nombre_simple(nombre));
create index on productos (nombre_simple(descripcion));
create index on obras (empresa_id, nombre_simple(nombre));
create index on contactos (empresa_id, nombre_simple(nombre));
create index on versiones (obra_id);
create index on versiones (contacto_id);

-- Cero es idéntica; más alto, menos parecida; nulo, no se parece. Los números no admiten errores.
create function parecido(buscada text, palabra text) returns numeric
language plpgsql immutable set search_path = '' as $$
declare errores integer;
begin
  if palabra = buscada then return 0; end if;
  if starts_with(palabra, buscada) then return 0.5; end if;
  if length(buscada) < 3 or buscada ~ '^[0-9]' then return null; end if;
  if strpos(palabra, buscada) > 0 then return 0.7; end if;
  errores := case
    -- Dos letras volteadas son un solo error.
    when length(buscada) = length(palabra) and translate(buscada, palabra, '') = '' and translate(palabra, buscada, '') = ''
      then least(extensions.levenshtein_less_equal(buscada, palabra, 2), 3) - 1
    when length(buscada) = 3 then extensions.levenshtein_less_equal(buscada, palabra, 2)
    -- También contra el principio, porque se busca mientras se escribe.
    else least(extensions.levenshtein_less_equal(buscada, palabra, 2),
      extensions.levenshtein_less_equal(buscada, left(palabra, length(buscada)), 2))
  end;
  return case when errores <= case when length(buscada) < 5 then 1 else 2 end then errores end;
end $$;

-- De "todas", las que se parecen a cada una de las buscadas. Cada palabra se compara una vez,
-- aunque esté en miles de renglones.
create function parecidas(buscadas text[], todas text[])
returns table (lugar bigint, palabra text, valor numeric)
language sql immutable set search_path = '' as $$
  select b.lugar, t.palabra, d.valor
  from unnest(buscadas) with ordinality b (palabra, lugar)
  join unnest(todas) t (palabra)
    -- Primero lo barato: los números, que crecen con cada folio, solo se comparan con números.
    on case when b.palabra < 'a' or length(b.palabra) < 3 then starts_with(t.palabra, b.palabra)
      else t.palabra >= 'a' and length(t.palabra) >= length(b.palabra) - 2 end
  cross join lateral (select public.parecido(b.palabra, t.palabra) as valor offset 0) d
  where d.valor is not null
$$;

-- Basta la mitad de las palabras buscadas o de las del nombre, para que lo nuevo muestre lo que ya
-- existe: "EJEMPLO SA DE CV" encuentra "EJEMPLO". Sin texto, las más recientes.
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
  )
  select e.id, e.nombre, o.nombre, c.nombre,
    -- Solo si todas sus palabras son iguales hace falta comparar el nombre.
    h.valor = 0 and public.nombre_simple(e.nombre) = simple is true as igual
  from busqueda cross join public.empresas e
  left join halladas h on h.id = e.id
  left join lateral (
    select v.obra_id, v.contacto_id, v.creado_en from public.versiones v
    where v.empresa_id = e.id order by v.creado_en desc limit 1
  ) ultima on true
  left join public.obras o on o.id = ultima.obra_id
  left join public.contactos c on c.id = ultima.contacto_id
  where e.unida_a is null
    and (buscadas = '{}' or h.cuantas * 2 >= least(cardinality(buscadas), cardinality(e.palabras)))
  order by igual desc, h.valor + 10 * (cardinality(buscadas) - h.cuantas), ultima.creado_en desc nulls last, e.nombre
  limit 20
$$;

-- Sin texto, los que más se cotizan.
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
  ), elegidos as materialized (
    select p.id, p.descripcion, h.valor = 0 and public.nombre_simple(p.descripcion) = simple is true as igual,
      h.valor + 10 * (cardinality(buscadas) - h.cuantas) as valor, coalesce(c.folios, 0) as folios
    from busqueda cross join public.productos p
    left join hallados h on h.id = p.id
    left join cotizados c on c.producto_id = p.id
    where p.unida_a is null
      and (buscadas = '{}' or h.cuantas * 2 >= least(cardinality(buscadas), cardinality(p.palabras)))
    order by igual desc, valor, folios desc, p.descripcion
    limit 20
  )
  select e.id, e.descripcion, (
      select pp.unitario from public.precios_producto pp
      where pp.producto_id = e.id order by pp.creado_en desc limit 1
    ), e.igual
  from elegidos e order by e.igual desc, e.valor, e.folios desc, e.descripcion
$$;

-- Lo que se busca de cada folio. Nadie lo escribe: la base lo calcula de nuevo cuando algo del folio
-- cambia. "movimiento" crece con cada cambio, para mandar a cada equipo solo lo que no tiene.
create sequence movimientos;
create table folios_indice (
  folio_id uuid primary key references folios,
  movimiento bigint not null unique,
  estatus text not null,
  palabras text[] not null
);
alter table folios_indice enable row level security;
create policy leer on folios_indice for select to authenticated
  using ((select public.permiso()) in ('total', 'operador'));
grant select on folios_indice to authenticated;
create trigger sin_borrar before delete on folios_indice for each statement execute function impedir();

create function indexar(cuales uuid[]) returns void
language plpgsql security definer set search_path = '' as $$
begin
  -- Uno a la vez hasta terminar de guardar: así, quien ve un movimiento ya puede ver todos los
  -- anteriores, y ningún equipo se salta uno.
  perform pg_advisory_xact_lock(hashtext('folios_indice'));
  insert into public.folios_indice (folio_id, movimiento, estatus, palabras)
  select f.id, nextval('public.movimientos'),
    (select estatus from public.folios_estado where folio_id = f.id), array(select distinct unnest(public.palabras(
    -- La fecha de un folio es la de su versión 1.
    concat_ws(' ', f.folio, f.numero, to_char(dia, 'FMDD DD MM YYYY FMDD/FMMM/YYYY DD/MM/YYYY DD/MM/YY'),
      public.mes(v1.creado_en)))
    || e.palabras || public.palabras(coalesce(o.nombre, ''))))
  from public.folios f
  join public.versiones v on v.id = f.version_vigente_id
  join public.versiones v1 on v1.folio_id = f.id and v1.numero = 1
  join public.empresas e on e.id = v.empresa_id
  left join public.obras o on o.id = v.obra_id
  cross join lateral (select v1.creado_en at time zone 'America/Mexico_City' as dia) x
  where f.id = any (cuales)
  order by f.numero
  on conflict (folio_id) do update set movimiento = excluded.movimiento, estatus = excluded.estatus,
    palabras = excluded.palabras;
end $$;

create function al_mover_folio() returns trigger
language plpgsql security definer set search_path = '' as $$
declare suyo jsonb := to_jsonb(new);
begin
  perform public.indexar(case
    when tg_table_name = 'folios' then array[(suyo ->> 'id')::uuid]
    when tg_table_name in ('costos', 'maquinaria_estatus') then
      array(select folio_id from public.partidas where id = (suyo ->> 'partida_id')::uuid)
    when tg_table_name = 'productos' then
      array(select distinct folio_id from public.version_partidas where producto_id = (suyo ->> 'id')::uuid)
    when tg_table_name in ('empresas', 'obras', 'contactos') then
      array(select v.folio_id from public.versiones v join public.folios f on f.version_vigente_id = v.id
        where v.empresa_id = (suyo ->> 'id')::uuid or v.obra_id = (suyo ->> 'id')::uuid
          or v.contacto_id = (suyo ->> 'id')::uuid)
    else array[(suyo ->> 'folio_id')::uuid] end);
  return null;
end $$;
revoke execute on function indexar(uuid[]), al_mover_folio() from public, anon, authenticated;

-- Al terminar de guardar, cuando ya está todo lo del folio.
do $$
declare t record;
begin
  for t in select * from (values
    ('folios', 'insert or update', 'true'), ('entregas', 'insert or update', 'true'),
    ('entrega_partidas', 'insert or update', 'true'), ('cancelaciones', 'insert or update', 'true'),
    ('costos', 'insert', 'true'), ('maquinaria_estatus', 'insert', 'true'),
    ('archivos', 'insert or update', 'new.tipo = ''comprobante'''),
    ('empresas', 'update', 'old.nombre <> new.nombre'), ('obras', 'update', 'old.nombre <> new.nombre'),
    ('contactos', 'update', '(old.nombre, old.telefono) is distinct from (new.nombre, new.telefono)'),
    ('productos', 'update', '(old.descripcion, old.categoria) is distinct from (new.descripcion, new.categoria)')
  ) x (tabla, cuando, si) loop
    execute format('create constraint trigger mover_folio after %s on public.%I
      deferrable initially deferred for each row when (%s) execute function public.al_mover_folio()',
      t.cuando, t.tabla, t.si);
  end loop;
end $$;
select indexar(array(select id from folios));

-- Igual que antes: por folio, empresa, obra o fecha, con todas las palabras. Sin texto, los más nuevos.
create or replace function buscar_folios(texto text, solo text[] default null, cuantos integer default 100)
returns table (folio text, fecha text, empresa text, obra text, estatus text, falta_precio boolean, total numeric)
language plpgsql stable set search_path = '' as $$
declare
  buscadas text[] := public.palabras(texto);
  exacto integer := substring(upper(texto) from '^\s*(?:SIC)?[\s-]*0*([0-9]{1,9})\s*$');
  hallados uuid[];
  valores numeric[];
begin
  if public.permiso() is distinct from 'total' then
    raise exception 'No tienes permiso para ver folios' using errcode = '42501';
  end if;
  if buscadas = '{}' and btrim(texto) <> '' then return; end if; -- Un signo suelto no trae todo.
  -- ponytail: compara con las palabras de todos los folios: 0.1 s con 6,000 y 0.5 s con 30,000. Si llega
  -- a pesar, guardar aparte cada palabra una sola vez, con índice.
  -- Primero cuáles y después sus datos: junto, la base a veces calcula mal cuántos serán y tarda segundos.
  if buscadas <> '{}' then
    with parecidas as materialized (
      select * from public.parecidas(buscadas,
        array(select distinct unnest(i.palabras) from public.folios_indice i))
    )
    select array_agg(x.folio_id), array_agg(x.valor) into hallados, valores from (
      select y.folio_id, sum(y.valor) as valor from (
        select i.folio_id, p.lugar, min(p.valor) as valor
        from public.folios_indice i cross join lateral unnest(i.palabras) w (palabra) join parecidas p using (palabra)
        group by i.folio_id, p.lugar
      ) y group by y.folio_id having count(*) = cardinality(buscadas)
    ) x;
  end if;
  return query
  with elegidos as materialized (
    select z.*, row_number() over () as lugar from (
      select f.id, f.folio, f.version_vigente_id, i.estatus
      from unnest(hallados, valores) h (id, valor)
      join public.folios f on f.id = h.id
      join public.folios_indice i on i.folio_id = f.id
      where solo is null or i.estatus = any (solo)
      order by f.numero is not distinct from exacto desc, h.valor, f.numero desc limit cuantos
    ) z
    union all
    select z.*, row_number() over () from (
      select f.id, f.folio, f.version_vigente_id, i.estatus
      from public.folios f join public.folios_indice i on i.folio_id = f.id
      where buscadas = '{}' and (solo is null or i.estatus = any (solo))
      order by f.numero desc limit cuantos
    ) z
  )
  select x.folio, public.fecha_corta(v1.creado_en), e.nombre, o.nombre, x.estatus,
    -- Igual que en Avisos: importa cuando ya hubo entrega.
    x.estatus in ('En parte', 'Entregado')
      and exists (select from public.version_partidas r where r.version_id = v.id and r.producto_id is not null
        and not exists (select from public.partida_precios pp
          where pp.version_id = r.version_id and pp.partida_id = r.partida_id))
      and exists (select from public.partidas_sin_precio(x.id)),
    t.total
  from elegidos x
  join public.versiones v on v.id = x.version_vigente_id
  join public.versiones v1 on v1.folio_id = x.id and v1.numero = 1
  join public.empresas e on e.id = v.empresa_id
  left join public.obras o on o.id = v.obra_id
  join public.version_totales t on t.version_id = v.id
  order by x.lugar;
end $$;

drop function diferencia(text[], text); -- La reemplaza "parecido".

-- Todo lo de un folio, y si su PDF final está por crearse o ha fallado, en una sola consulta.
create function abrir_folio(folio_pedido text) returns jsonb
language sql stable set search_path = '' as $$
  select public.consultar_folio(folio_pedido) || jsonb_build_object('final', (
    select case when exists (select from public.bitacora b
        where b.folio_id = f.id and b.operacion = 'pdf_final' and b.resuelto_en is null)
      then 'fallo' else 'creando' end
    from public.folios f join public.finales q on q.folio_id = f.id
    where f.folio = folio_pedido and q.hecho is null))
$$;

-- Lo que el celular guarda de cada folio, sin lo vacío. Lo cancelado va sin productos: se quita.
create function folios_sin_senal(cuales uuid[]) returns jsonb
language sql stable set search_path = '' as $$
  select coalesce(jsonb_agg(case when fe.estatus = 'Cancelado' or p.partidas is null
    then jsonb_build_object('id', f.id, 'folio', f.folio)
    else jsonb_strip_nulls(jsonb_build_object(
      'id', f.id, 'folio', f.folio, 'estatus', fe.estatus,
      'empresa', e.nombre, 'obra', o.nombre, 'contacto', c.nombre, 'telefono', c.telefono,
      'partidas', p.partidas, 'entregas', n.entregas
    )) end order by f.numero desc), '[]')
  from public.folios f
  join public.folios_indice fe on fe.folio_id = f.id
  join public.versiones v on v.id = f.version_vigente_id
  join public.empresas e on e.id = v.empresa_id
  left join public.obras o on o.id = v.obra_id
  left join public.contactos c on c.id = v.contacto_id
  cross join lateral (
    select jsonb_agg(jsonb_build_object(
      'id', pe.partida_id, 'descripcion', pe.descripcion, 'pedido', pe.pedido,
      'entregado', pe.entregado, 'cancelado', pe.cancelado, 'falta', pe.falta,
      'pendiente', pe.pendiente,
      -- Solo si ya lo tiene: cuánto costó no hace falta en el celular.
      'con_costo', exists (select from public.costos where partida_id = pe.partida_id),
      'con_entrega', pe.con_entrega,
      -- Lo que pide Control de maquinaria: el equipo en renta y su último estatus.
      'categoria', pr.categoria, 'estatus', m.estatus, 'estatus_en', m.registrado_en
    ) order by pe.orden, pe.partida_id) as partidas
    from public.partidas_estado pe left join public.productos pr on pr.id = pe.producto_id
    left join lateral (select estatus, registrado_en from public.maquinaria_estatus
      where partida_id = pe.partida_id order by registrado_en desc nulls last, id limit 1) m on true
    where pe.folio_id = f.id
  ) p
  cross join lateral (
    select coalesce(jsonb_agg(jsonb_build_object(
      'id', en.id, 'fecha', en.entregada_en, 'recibe', en.recibe, 'telefono', en.telefono,
      'comentarios', en.comentarios,
      'comprobante', (select ruta from public.archivos where folio_id = f.id and entrega_id = en.id and tipo = 'comprobante'
        order by creado_en, id limit 1),
      'partidas', (select coalesce(jsonb_agg(jsonb_build_object('id', partida_id, 'cantidad', cantidad)
          order by partida_id), '[]')
        from public.entrega_partidas where entrega_id = en.id)
    ) order by en.entregada_en nulls first, en.recibida_en, en.id), '[]') as entregas
    from public.entregas en where en.folio_id = f.id
  ) n
  where f.id = any (cuales)
$$;

-- Lo que cambió desde "conocida", la huella de la última respuesta, en partes de 500 folios. Si no se
-- reconoce, todo desde el principio. Nulo si nada cambió.
create function cambios_sin_senal(conocida text default null) returns jsonb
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
  huella_resto := md5(resto::text);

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

revoke execute on function parecido(text, text), parecidas(text[], text[]), folios_sin_senal(uuid[]),
  cambios_sin_senal(text), abrir_folio(text) from public, anon;
grant execute on function parecido(text, text), parecidas(text[], text[]), folios_sin_senal(uuid[]),
  cambios_sin_senal(text), abrir_folio(text) to authenticated, service_role;
