-- Folios también se encuentran por sus productos (#107). Lo demás de la búsqueda sigue igual.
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
  -- ponytail: compara con las palabras de todos los folios y productos: 0.7 s con 30,000 y 2,500. Si llega
  -- a pesar, guardar aparte cada palabra una sola vez, con índice.
  -- Primero cuáles y después sus datos: junto, la base a veces calcula mal cuántos serán y tarda segundos.
  if buscadas <> '{}' then
    with parecidas as materialized (
      select * from public.parecidas(buscadas,
        array(select unnest(i.palabras) from public.folios_indice i union select unnest(p.palabras) from public.productos p))
    )
    select array_agg(x.folio_id), array_agg(x.valor) into hallados, valores from (
      select y.folio_id, sum(y.valor) as valor from (
        select z.folio_id, z.lugar, min(z.valor) as valor from (
          select i.folio_id, p.lugar, p.valor
          from public.folios_indice i cross join lateral unnest(i.palabras) w (palabra) join parecidas p using (palabra)
          union all
          -- Los de la versión en uso, y lo ya entregado aunque una versión nueva lo quitara.
          select r.folio_id, s.lugar, s.valor from (
            select p.id, s.lugar, min(s.valor) as valor
            from public.productos p cross join lateral unnest(p.palabras) w (palabra) join parecidas s using (palabra)
            group by p.id, s.lugar
          ) s
          join public.version_partidas r on r.producto_id = s.id
          join public.folios f on f.id = r.folio_id
          where r.version_id = f.version_vigente_id
            or r.partida_id in (select partida_id from public.entrega_partidas where cantidad is distinct from 0)
        ) z group by z.folio_id, z.lugar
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
