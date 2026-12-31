-- ENT-6: qué archivos puede descargar cada quien.
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

insert into archivos (folio_id, entrega_id, tipo, ruta)
  select md5('SIC801')::uuid, md5('entrega801')::uuid, tipo, 'SIC801/' || tipo
  from unnest(array['firma', 'foto', 'comprobante', 'final']) tipo;
insert into storage.objects (bucket_id, name)
  select 'archivos', 'SIC801/' || tipo
  from unnest(array['firma', 'foto', 'comprobante', 'final', 'cotizacion', 'comprobante-sin-anotar']) tipo;

create function pg_temp.puede_abrir(quien text) returns text[] language plpgsql as $$
declare nombres text[];
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', md5(quien)::uuid, 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
  select array_agg(name order by name) into nombres from storage.objects where name like 'SIC801/%';
  perform set_config('role', 'postgres', true);
  return nombres;
end $$;

select is(pg_temp.puede_abrir('operador'), array['SIC801/comprobante'],
  'ENT-6: el operador abre los comprobantes, nunca el PDF final ni la cotización');
select is(cardinality(pg_temp.puede_abrir('vendedor')), 6, 'VEN-1: el vendedor abre todos');
select is(pg_temp.puede_abrir('desactivado'), null, 'ADM-1: desactivado no abre ninguno');

select * from finish();
rollback;
