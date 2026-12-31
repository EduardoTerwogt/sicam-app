-- ENT-1, ENT-7: lo que el celular guarda para trabajar sin señal.
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

-- Un precio reconocible en cada lugar donde puede haber precios de venta o costos.
update partida_precios set unitario = 987654;
update version_precios set descuento_tipo = 'monto', descuento = 987654;
insert into precios_producto (producto_id, unitario) select id, 987654 from productos;
insert into costos (id, partida_id, unitario_sin_iva)
  values (gen_random_uuid(), md5('SIC801cemento')::uuid, 987654);

insert into archivos (folio_id, entrega_id, tipo, ruta)
  select md5('SIC801')::uuid, md5('entrega801')::uuid, tipo, tipo || '.pdf' from unnest(array['firma', 'comprobante', 'final']) tipo;

-- Sin fecha, como puede venir de las hojas.
insert into entregas (id, folio_id) values (md5('sin fecha')::uuid, md5('SIC801')::uuid);

create temp table datos (quien text, todo jsonb);
create function pg_temp.pedir(quien text, conocida text default null) returns void language plpgsql as $$
declare d jsonb;
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', md5(quien)::uuid, 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
  d := public.datos_sin_senal(conocida);
  perform set_config('role', 'postgres', true);
  insert into datos values (quien, d);
end $$;
select pg_temp.pedir('operador');
select pg_temp.pedir('vendedor');
create temp view folios_recibidos as
  select f ->> 'folio' as folio, f from datos, jsonb_array_elements(todo -> 'folios') f where quien = 'operador';

select is((select todo from datos where quien = 'operador'), (select todo from datos where quien = 'vendedor'),
  'ENT-1: el operador y el vendedor reciben lo mismo');
select ok((select todo::text !~ '987654|precio|unitario|iva|descuento|total' from datos where quien = 'operador'),
  'ENT-1: no trae ningún precio ni costo');

select results_eq($$select folio from folios_recibidos$$, array['SIC805', 'SIC803', 'SIC802', 'SIC801'],
  'ENT-1: trae lo pendiente y lo entregado, del más nuevo al más viejo; lo cancelado no');
select is((select f - 'id' - 'partidas' - 'entregas' from folios_recibidos where folio = 'SIC801'),
  '{"folio": "SIC801", "estatus": "En parte", "empresa": "CONSTRUCTORA EJEMPLO", "obra": "EDIFICIO MUESTRA",
    "contacto": "ING. PRUEBA", "telefono": "5500000000"}'::jsonb,
  'ENT-1: cada folio trae empresa, obra y contacto');
select results_eq($$select p ->> 'descripcion', (p ->> 'pedido')::numeric, (p ->> 'entregado')::numeric,
    (p ->> 'falta')::numeric, (p ->> 'pendiente')::boolean
    from folios_recibidos, jsonb_array_elements(f -> 'partidas') p where folio = 'SIC801'$$,
  $$values ('CEMENTO GRIS 50 KG', 12::numeric, 5::numeric, 7::numeric, true),
    ('VARILLA 3/8 12 M', 20, 0, 12, true),
    ('FLETE', null, 0, null, false)$$,
  'ENT-1: trae las cantidades de la versión vigente, sin las notas');
select is((select e -> 'recibe' from folios_recibidos, jsonb_array_elements(f -> 'entregas') e
    where folio = 'SIC801' and e ->> 'recibe' is not null), '"SR. RECIBE"'::jsonb, 'ENT-7: trae el historial');
select results_eq($$select f ->> 'folio', e ->> 'comprobante' from folios_recibidos, jsonb_array_elements(f -> 'entregas') e
    where f ->> 'folio' in ('SIC801', 'SIC803')$$, $$values ('SIC803', null), ('SIC801', null), ('SIC801', 'comprobante.pdf')$$,
  'ENT-6: cada entrega trae la ruta de su comprobante, y ninguna otra; sin fecha va primero');
select results_eq($$select p ->> 'descripcion', (p ->> 'con_entrega')::boolean
    from folios_recibidos, jsonb_array_elements(f -> 'partidas') p where folio = 'SIC801'$$,
  $$values ('CEMENTO GRIS 50 KG', true), ('VARILLA 3/8 12 M', false), ('FLETE', true)$$,
  'ENT-6: dice de cuáles productos ya hubo entrega');
select is((select p ->> 'estatus' from folios_recibidos, jsonb_array_elements(f -> 'partidas') p
    where p ->> 'categoria' = 'MAQUINARIA' and p ->> 'descripcion' like 'REVOLVEDORA%'), 'En obra',
  'ENT-7: trae la maquinaria con su último estatus');
select is((select jsonb_array_length(todo -> 'proveedores') from datos where quien = 'operador'), 2,
  'ENT-7: trae los proveedores');

select pg_temp.pedir('operador', (select todo ->> 'huella' from datos where quien = 'operador'));
select is((select count(*)::int from datos where quien = 'operador' and todo is null), 1,
  'ENT-7: si nada cambió, no lo vuelve a mandar');
update empresas set nombre = 'OTRO NOMBRE' where id = md5('demo')::uuid;
delete from datos where todo is null;
select pg_temp.pedir('operador', (select todo ->> 'huella' from datos where quien = 'operador'));
select is((select count(*)::int from datos where todo::text like '%OTRO NOMBRE%'), 1,
  'ENT-7: si algo cambió, manda todo');

select throws_ok($$select pg_temp.pedir('desactivado')$$, '42501', 'No tienes permiso para ver entregas',
  'ADM-1: desactivado recibe un error, no una lista vacía');

select * from finish();
rollback;
