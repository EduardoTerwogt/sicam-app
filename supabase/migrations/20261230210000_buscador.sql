-- Buscador (#9): ignora acentos, orden y errores pequeños. Corre con los permisos de quien
-- pregunta: el operador no recibe precios.
create extension if not exists unaccent with schema extensions;
create extension if not exists fuzzystrmatch with schema extensions;

-- "Varílla 3/8 50KG" son cuatro palabras: varilla, 3/8, 50 y kg.
create function palabras(texto text) returns text[]
language sql stable set search_path = '' as $$
  select coalesce(array_agg(left(p[1], 60)), '{}')
  from regexp_matches(lower(extensions.unaccent(left(texto, 200))),
    '[0-9]+(?:[./][0-9]+)*|[a-z]+', 'g') p
$$;

-- Cero es idéntico; más alto, menos parecido; vacío, no se parece. Basta la mitad de las
-- palabras buscadas o de las del nombre, para que lo nuevo muestre lo que ya existe: "EJEMPLO
-- SA DE CV" encuentra "EJEMPLO". Los números no admiten errores.
-- ponytail: revisa todo el catálogo; con 2,000 productos tarda 0.2 s. Si crece mucho, guardar
-- "palabras" en una columna.
create function diferencia(buscadas text[], nombre text) returns numeric
language plpgsql stable set search_path = '' as $$
declare suyas text[];
begin
  if buscadas = '{}' then return 0; end if;
  suyas := public.palabras(nombre); -- Una vez, no por cada palabra buscada.
  return (
    select case when count(d) * 2 >= least(count(*), cardinality(suyas))
      then coalesce(sum(d), 0) + 10 * (count(*) - count(d)) end
    from unnest(buscadas) b cross join lateral (
      select min(case
        when p = b then 0
        when starts_with(p, b) then 0.5
        when length(b) < 3 or b ~ '^[0-9]' then null
        when strpos(p, b) > 0 then 0.7
        when errores <= case when length(b) < 5 then 1 else 2 end then errores
      end) as d
      from unnest(suyas) p cross join lateral (
        -- También contra el principio, porque se busca mientras se escribe.
        select case
          -- Dos letras volteadas son un solo error.
          when length(b) = length(p) and translate(b, p, '') = '' and translate(p, b, '') = ''
            then least(extensions.levenshtein_less_equal(b, p, 2), 3) - 1
          when length(b) = 3 then extensions.levenshtein_less_equal(b, p, 2)
          else least(extensions.levenshtein_less_equal(b, p, 2),
            extensions.levenshtein_less_equal(b, left(p, length(b)), 2))
        end as errores
      ) e
    ) x
  );
end $$;

create function nombre_simple(nombre text) returns text
language sql stable set search_path = '' as $$
  select upper(extensions.unaccent(regexp_replace(btrim(nombre), '\s+', ' ', 'g')))
$$;

-- "offset 0" hace que la diferencia se calcule una sola vez por renglón.
-- Sin texto, las más recientes.
create function buscar_empresas(texto text)
returns table (id uuid, nombre text, obra text, contacto text, igual boolean)
language sql stable set search_path = '' as $$
  with busqueda as materialized (
    select buscadas, public.nombre_simple(texto) as simple from public.palabras(texto) buscadas
    where buscadas <> '{}' or btrim(texto) = '' -- Un signo suelto no trae todo.
  )
  select e.id, e.nombre, o.nombre, c.nombre, public.nombre_simple(e.nombre) = simple as igual
  from busqueda cross join public.empresas e
  cross join lateral (select public.diferencia(buscadas, e.nombre) as valor offset 0) d
  left join lateral (
    select v.obra_id, v.contacto_id, v.creado_en from public.versiones v
    where v.empresa_id = e.id order by v.creado_en desc limit 1
  ) ultima on true
  left join public.obras o on o.id = ultima.obra_id
  left join public.contactos c on c.id = ultima.contacto_id
  where e.unida_a is null and d.valor is not null
  order by igual desc, d.valor, ultima.creado_en desc nulls last, e.nombre
  limit 20
$$;

-- Sin texto, los que más se cotizan.
create function buscar_productos(texto text)
returns table (id uuid, nombre text, unitario numeric, igual boolean)
language sql stable set search_path = '' as $$
  with busqueda as materialized (
    select buscadas, public.nombre_simple(texto) as simple from public.palabras(texto) buscadas
    where buscadas <> '{}' or btrim(texto) = '' -- Un signo suelto no trae todo.
  )
  select p.id, p.descripcion, (
      select pp.unitario from public.precios_producto pp
      where pp.producto_id = p.id order by pp.creado_en desc limit 1
    ), public.nombre_simple(p.descripcion) = simple as igual
  from busqueda cross join public.productos p
  cross join lateral (select public.diferencia(buscadas, p.descripcion) as valor offset 0) d
  where p.unida_a is null and d.valor is not null
  order by igual desc, d.valor, (
    select count(distinct vp.folio_id) from public.version_partidas vp where vp.producto_id = p.id
  ) desc, p.descripcion
  limit 20
$$;

grant execute on function palabras(text), diferencia(text[], text), nombre_simple(text),
  buscar_empresas(text), buscar_productos(text) to authenticated, service_role;
