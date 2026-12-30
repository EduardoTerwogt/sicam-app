-- Datos inventados para construir y probar. Solo se cargan en la base local.
-- md5('texto')::uuid da un id fijo y legible: md5('SIC801')::uuid es siempre el mismo.

-- Entran como vendedor, operador o desactivado, con la contraseña "inventada".
insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
  confirmation_token, recovery_token, email_change, email_change_token_new)
select '00000000-0000-0000-0000-000000000000', md5(usuario)::uuid, 'authenticated', 'authenticated',
  usuario || '@sicam.internal', extensions.crypt('inventada', extensions.gen_salt('bf')), now(),
  '{"provider": "email", "providers": ["email"]}', '{}', now(), now(), '', '', '', ''
from unnest(array['vendedor', 'operador', 'desactivado']) usuario;

insert into auth.identities (provider_id, user_id, identity_data, provider, created_at, updated_at)
select id, id, jsonb_build_object('sub', id, 'email', email), 'email', now(), now() from auth.users;

insert into usuarios (id, nombre, permiso, activo) values
  (md5('vendedor')::uuid, 'VENDEDOR DEMO', 'total', true),
  (md5('operador')::uuid, 'OPERADOR DEMO', 'operador', true),
  (md5('desactivado')::uuid, 'DESACTIVADO DEMO', 'total', false);

insert into empresas (id, nombre, iva_usual) values
  (md5('ejemplo')::uuid, 'CONSTRUCTORA EJEMPLO', true),
  (md5('demo')::uuid, 'GRUPO DEMO', false),
  (md5('modelo')::uuid, 'TALLER MODELO', null);

insert into obras (id, empresa_id, nombre) values
  (md5('muestra')::uuid, md5('ejemplo')::uuid, 'EDIFICIO MUESTRA'),
  (md5('oficinas')::uuid, md5('ejemplo')::uuid, 'OFICINAS'),
  (md5('bodega')::uuid, md5('demo')::uuid, 'BODEGA 1');

insert into contactos (id, empresa_id, nombre, correo, telefono) values
  (md5('prueba')::uuid, md5('ejemplo')::uuid, 'ING. PRUEBA', 'prueba@example.com', '5500000000'),
  (md5('ficticia')::uuid, md5('ejemplo')::uuid, 'LIC. FICTICIA', null, '5500000003'),
  (md5('arq')::uuid, md5('demo')::uuid, 'ARQ. MODELO', 'modelo@example.com', '5500000001'),
  (md5('sr')::uuid, md5('modelo')::uuid, 'SR. MUESTRA', null, '5500000002');

-- ING. PRUEBA está en dos obras; EDIFICIO MUESTRA tiene dos contactos; SR. MUESTRA no tiene obra.
insert into obra_contactos (obra_id, contacto_id) values
  (md5('muestra')::uuid, md5('prueba')::uuid),
  (md5('muestra')::uuid, md5('ficticia')::uuid),
  (md5('oficinas')::uuid, md5('prueba')::uuid),
  (md5('bodega')::uuid, md5('arq')::uuid);

insert into productos (id, descripcion, categoria) values
  (md5('cemento')::uuid, 'CEMENTO GRIS 50 KG', null),
  (md5('varilla')::uuid, 'VARILLA 3/8 12 M', null),
  (md5('disco')::uuid, 'DISCO DE CORTE 14 IN', null),
  (md5('pala')::uuid, 'PALA CUADRADA', null),
  (md5('flete')::uuid, 'FLETE', null),
  (md5('rotomartillo')::uuid, 'ROTOMARTILLO|7 DIAS', 'MAQUINARIA'),
  (md5('revolvedora')::uuid, 'REVOLVEDORA 1 SACO|30 DIAS', 'MAQUINARIA');

insert into precios_producto (producto_id, unitario, creado_en) values
  (md5('cemento')::uuid, 190, now() - interval '60 days'),
  (md5('cemento')::uuid, 200, now() - interval '10 days'),
  (md5('varilla')::uuid, 150, now() - interval '60 days'),
  (md5('pala')::uuid, 180, now() - interval '60 days'),
  (md5('flete')::uuid, 350, now() - interval '60 days'),
  (md5('rotomartillo')::uuid, 900, now() - interval '60 days'),
  (md5('revolvedora')::uuid, 2500, now() - interval '60 days');

insert into proveedores (id, nombre, ubicacion) values
  (md5('proveedor1')::uuid, 'PROVEEDOR DE PRUEBA', 'CALLE INVENTADA 1'),
  (md5('proveedor2')::uuid, 'FERRETERÍA FICTICIA', null);

-- SIC801 en parte, con dos versiones · SIC802 pendiente · SIC803 entregado, falta precio
-- SIC804 cancelado · SIC805 renta entregada
begin;
insert into folios (id, numero, version_vigente_id)
select md5('SIC' || n)::uuid, n, md5('SIC' || n || '-v' || vigente)::uuid
from (values (801, 2), (802, 1), (803, 1), (804, 1), (805, 1)) f (n, vigente);

insert into versiones (id, folio_id, numero, empresa_id, obra_id, contacto_id, creado_en)
select md5('SIC' || n || '-v' || v)::uuid, md5('SIC' || n)::uuid, v,
  md5(empresa)::uuid, md5(obra)::uuid, md5(contacto)::uuid, now() - dias * interval '1 day'
from (values
  (801, 1, 'ejemplo', 'muestra', 'prueba', 5),
  (801, 2, 'ejemplo', 'muestra', 'prueba', 4),
  (802, 1, 'demo', 'bodega', 'arq', 28),
  (803, 1, 'modelo', null, 'sr', 3),
  (804, 1, 'ejemplo', 'oficinas', 'prueba', 40),
  (805, 1, 'demo', 'bodega', 'arq', 9)
) x (n, v, empresa, obra, contacto, dias);

-- Una partida por folio y producto; las notas no llevan producto, cantidad ni precio.
create temp table captura (n int, v int, orden int, clave text, cantidad numeric, unitario numeric, nota text);
insert into captura values
  (801, 1, 1, 'cemento', 10, 200, null),
  (801, 1, 2, 'varilla', 20, 150, null),
  (801, 2, 1, 'cemento', 12, 200, null),
  (801, 2, 2, 'varilla', 20, 150, null),
  (801, 2, 3, 'flete', null, 350, null),
  (801, 2, 4, 'nota', null, null, 'ENTREGAR ANTES DE LAS 12'),
  (802, 1, 1, 'pala', 4, 180, null),
  (802, 1, 2, 'disco', 10, null, null),
  (803, 1, 1, 'disco', 2, null, null),
  (804, 1, 1, 'pala', 1, 180, null),
  (805, 1, 1, 'rotomartillo', 1, 900, null),
  (805, 1, 2, 'revolvedora', 2, 2500, null);

insert into partidas (id, folio_id)
select distinct md5('SIC' || n || clave)::uuid, md5('SIC' || n)::uuid from captura;

insert into version_partidas (folio_id, version_id, partida_id, orden, producto_id, nota, cantidad)
select md5('SIC' || n)::uuid, md5('SIC' || n || '-v' || v)::uuid, md5('SIC' || n || clave)::uuid,
  orden, p.id, nota, cantidad
from captura left join productos p on p.id = md5(clave)::uuid;

insert into version_precios (version_id, con_iva, descuento_tipo, descuento)
select id, folio_id = md5('SIC801')::uuid,
  case when folio_id = md5('SIC801')::uuid then 'porcentaje' end,
  case when folio_id = md5('SIC801')::uuid then 10 end
from versiones;

insert into partida_precios (version_id, partida_id, unitario)
select md5('SIC' || n || '-v' || v)::uuid, md5('SIC' || n || clave)::uuid, unitario
from captura where unitario is not null;
drop table captura;
commit;

insert into entregas (id, folio_id, recibe, telefono, comentarios, entregada_en) values
  (md5('entrega801')::uuid, md5('SIC801')::uuid, 'SR. RECIBE', '5500000009', 'FALTA CEMENTO', now() - interval '3 days'),
  (md5('entrega803')::uuid, md5('SIC803')::uuid, 'SR. MUESTRA', '5500000002', null, now() - interval '2 days'),
  (md5('entrega805')::uuid, md5('SIC805')::uuid, 'ARQ. MODELO', '5500000001', null, now() - interval '9 days');

insert into entrega_partidas (folio_id, entrega_id, partida_id, cantidad) values
  (md5('SIC801')::uuid, md5('entrega801')::uuid, md5('SIC801cemento')::uuid, 5),
  (md5('SIC801')::uuid, md5('entrega801')::uuid, md5('SIC801flete')::uuid, null),
  (md5('SIC803')::uuid, md5('entrega803')::uuid, md5('SIC803disco')::uuid, 2),
  (md5('SIC805')::uuid, md5('entrega805')::uuid, md5('SIC805rotomartillo')::uuid, 1),
  (md5('SIC805')::uuid, md5('entrega805')::uuid, md5('SIC805revolvedora')::uuid, 2);

insert into cobros (folio_id, forma, fecha) values (md5('SIC805')::uuid, 'Efectivo', null);

insert into cancelaciones (folio_id, partida_id, cantidad) values
  (md5('SIC801')::uuid, md5('SIC801varilla')::uuid, 8),
  (md5('SIC804')::uuid, md5('SIC804pala')::uuid, 1);

insert into costos (id, partida_id, proveedor_id, unitario_sin_iva, registrado_en) values
  (md5('costo1')::uuid, md5('SIC801cemento')::uuid, md5('proveedor1')::uuid, 150, now() - interval '3 days'),
  (md5('costo2')::uuid, md5('SIC803disco')::uuid, md5('proveedor2')::uuid, 80, now() - interval '2 days');

insert into maquinaria_estatus (id, partida_id, estatus, registrado_en) values
  (md5('estatus1')::uuid, md5('SIC805revolvedora')::uuid, 'En obra', now() - interval '9 days');
