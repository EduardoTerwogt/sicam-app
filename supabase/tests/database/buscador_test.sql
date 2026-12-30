-- Usa los datos inventados de seed.sql y no deja nada guardado.
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.productos(texto text) returns text[] language sql as
  $$select coalesce(array_agg(nombre), '{}') from public.buscar_productos(texto)$$;
create function pg_temp.empresas(texto text) returns text[] language sql as
  $$select coalesce(array_agg(nombre), '{}') from public.buscar_empresas(texto)$$;

-- 2,000 productos inventados, además de los de seed.sql.
insert into productos (descripcion)
select concat_ws(' ', material, acabado, medida || ' IN', 'MOD', n)
from (select n, (array['TORNILLO', 'TUBO', 'CABLE', 'PINTURA', 'LÁMINA', 'BROCA', 'CODO', 'ÁNGULO'])[1 + n % 8] as material,
  (array['GALVANIZADO', 'NEGRO', 'DE COBRE', 'REFORZADO', 'BLANCO'])[1 + n % 5] as acabado,
  (array['1/2', '3/4', '1', '2.5'])[1 + n / 40 % 4] as medida
  from generate_series(1, 2000) n) x;
analyze productos;

select is((pg_temp.productos('CEMENTO GRIS 50 KG'))[1], 'CEMENTO GRIS 50 KG', 'COT-1: tal cual');
select is((pg_temp.productos('50 kg gris cemento'))[1], 'CEMENTO GRIS 50 KG', 'COT-1: palabras en otro orden');
select is((pg_temp.productos('cemebto gris'))[1], 'CEMENTO GRIS 50 KG', 'COT-1: una letra mal');
select is((pg_temp.productos('gris 50kg cmento'))[1], 'CEMENTO GRIS 50 KG', 'COT-1: otro orden, una letra de menos y sin espacio');
select is((pg_temp.productos('pela'))[1], 'PALA CUADRADA', 'COT-1: una letra mal en una palabra corta');
select is((pg_temp.productos('disoc'))[1], 'DISCO DE CORTE 14 IN', 'COT-1: letras volteadas');
select is((pg_temp.productos('plaa'))[1], 'PALA CUADRADA', 'COT-1: letras volteadas en una palabra corta');
insert into productos (descripcion) values ('CODO PVC 90');
select is(pg_temp.productos('pcv'), array['CODO PVC 90'], 'COT-1: letras volteadas en tres letras');
select is((pg_temp.productos('Cemént'))[1], 'CEMENTO GRIS 50 KG', 'COT-1: a medio escribir y con acento');
select matches((pg_temp.productos('angulo'))[1], '^ÁNGULO', 'COT-1: encuentra sin escribir el acento');
select is((pg_temp.productos('martillo'))[1], 'ROTOMARTILLO|7 DIAS', 'COT-1: una parte de la palabra');
select is(pg_temp.productos('3/9'), '{}', 'COT-1: las medidas no admiten errores');
select is(pg_temp.empresas('ejenplo constructora'), array['CONSTRUCTORA EJEMPLO'], 'COT-1: empresa en otro orden y con error');

select is((pg_temp.productos('cemento gris marca nueva'))[1], 'CEMENTO GRIS 50 KG', 'COT-3: lo nuevo muestra los parecidos');
select is((pg_temp.empresas('constructora ejemplo sa de cv'))[1], 'CONSTRUCTORA EJEMPLO',
  'COT-3: agregar palabras al nombre no esconde el que ya existe');
select is(pg_temp.productos('zzzzzz'), '{}', 'COT-3: sin parecidos no inventa');
select is(pg_temp.productos('"'), '{}', 'COT-3: un signo no trae todo');
select is((select igual from buscar_productos('  cemento  grís 50 kg ') limit 1), true, 'COT-3: reconoce el que ya existe');
select is((select bool_or(igual) from buscar_productos('cemento gris')), false, 'COT-3: un parecido no es el mismo');

select is((select unitario from buscar_productos('cemento gris') limit 1), 200::numeric, 'COT-2: trae el último precio');
select is((select unitario from buscar_productos('disco de corte') limit 1), null, 'COT-5: sin precio queda vacío');
select results_eq($$select obra, contacto from buscar_empresas('constructora ejemplo')$$,
  $$values ('EDIFICIO MUESTRA', 'ING. PRUEBA')$$, 'COT-1: muestra la última obra y contacto');
select is((pg_temp.productos(''))[1:2], array['DISCO DE CORTE 14 IN', 'PALA CUADRADA'], 'Sin texto, los que más se cotizan');
select is((pg_temp.empresas(''))[1], 'TALLER MODELO', 'Sin texto, las más recientes');
select is(cardinality(pg_temp.productos('tornillo')), 20, 'Trae 20 como máximo');
select lives_ok(format('select buscar_productos(%L)', repeat('a', 5000)), 'Un texto enorme no falla');

update empresas set unida_a = md5('ejemplo')::uuid where id = md5('demo')::uuid;
select ok('GRUPO DEMO' <> all (pg_temp.empresas('grupo demo')), 'VEN-6: lo unido ya no aparece');

create function pg_temp.entrar(usuario text) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', md5(usuario)::uuid, 'role', 'authenticated')::text, true),
    set_config('role', 'authenticated', true)
$$;
grant usage on schema extensions to authenticated;
select pg_temp.entrar('operador');
create temp table visto on commit drop as select * from buscar_productos('cemento gris') limit 1;
reset role;
select is((select unitario from visto), null, 'ADM-1: el operador no recibe el precio');
select is((select nombre from visto), 'CEMENTO GRIS 50 KG', 'ADM-1: aunque sí encuentra el producto');
select pg_temp.entrar('desactivado');
create temp table nadie on commit drop as select * from buscar_productos('');
reset role;
select is_empty('select * from nadie', 'ADM-1: un desactivado no encuentra nada');

select pg_temp.entrar('vendedor');
select performs_ok($$select * from buscar_productos('tornilo galvanisado 1/2 in reforsado')$$, 1000,
  'COT-1: menos de un segundo con 2,000 productos');
reset role;
select ok(not has_function_privilege('anon', 'public.buscar_productos(text)', 'execute')
  and not has_function_privilege('anon', 'public.buscar_empresas(text)', 'execute'), 'Sin entrar no se busca');

select * from finish();
rollback;
