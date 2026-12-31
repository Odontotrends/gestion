-- Odontotrends Gestión: módulos clínicos, agenda, caja y reportes.
create extension if not exists btree_gist with schema public;
alter table app.auditoria add column if not exists paciente uuid;
create index if not exists auditoria_paciente on app.auditoria (paciente, id desc) where paciente is not null;

create table if not exists app.profesionales (
  id uuid primary key default gen_random_uuid(), clinica uuid not null references app.clinicas,
  nombre text not null check (length(btrim(nombre)) between 2 and 120), especialidad text not null default '', cop text not null default '', rne text not null default '',
  usuario uuid references app.perfiles, sedes uuid[] not null default '{}', activo boolean not null default true);
create table if not exists app.precios (
  id uuid primary key default gen_random_uuid(), clinica uuid not null references app.clinicas, nombre text not null check (length(btrim(nombre)) between 2 and 160),
  area text not null default '', unidad text not null default '', precio numeric(10,2) check (precio >= 0), activo boolean not null default true, orden int not null default 999,
  unique (clinica, nombre));
create table if not exists app.pacientes (
  id uuid primary key default gen_random_uuid(), clinica uuid not null references app.clinicas,
  tipo_doc text not null check (tipo_doc in ('DNI','Carné de extranjería','Pasaporte','Sin documento')), doc text not null,
  nombre text not null check (length(btrim(nombre)) between 3 and 160), nacimiento date check (nacimiento > '1900-01-01'), telefono text not null default '',
  datos jsonb not null default '{}', antecedentes jsonb not null default '{}', alergias text not null default '', alta_basica date,
  creado timestamptz not null default now(), unique (clinica, tipo_doc, doc), unique (id, clinica));
alter table app.pacientes add column if not exists sede_registro uuid references app.sedes, add column if not exists historia text not null default '';
do $$ begin if not exists (select 1 from pg_constraint where conname = 'pacientes_historia') then alter table app.pacientes add constraint pacientes_historia check (historia in ('','Sí','No')); end if; end $$;
create table if not exists app.citas (
  id uuid primary key default gen_random_uuid(), clinica uuid not null references app.clinicas, sede uuid not null, profesional uuid not null references app.profesionales,
  paciente uuid, nombre text not null, telefono text not null default '', inicio timestamptz not null, minutos int not null check (minutos between 15 and 480),
  motivo text not null default '', nota text not null default '', recordada timestamptz,
  estado text not null default 'por_confirmar' check (estado in ('por_confirmar','confirmada','en_sala','atendida','no_vino','cancelada')),
  rango tstzrange not null, creado timestamptz not null default now(),
  foreign key (sede, clinica) references app.sedes (id, clinica), foreign key (paciente, clinica) references app.pacientes (id, clinica),
  constraint cita_cruzada exclude using gist (profesional with =, rango with &&) where (estado <> 'cancelada'));
create index if not exists citas_dia on app.citas (sede, inicio);
create table if not exists app.espera (
  id uuid primary key default gen_random_uuid(), clinica uuid not null, sede uuid not null, paciente uuid, nombre text not null, telefono text not null default '',
  motivo text not null default '', minutos int not null default 30, activa boolean not null default true, creado timestamptz not null default now(),
  foreign key (sede, clinica) references app.sedes (id, clinica), foreign key (paciente, clinica) references app.pacientes (id, clinica));
create table if not exists app.odontogramas (
  id uuid primary key default gen_random_uuid(), paciente uuid not null references app.pacientes, tipo text not null check (tipo in ('inicial','evolucion')),
  datos jsonb not null default '{}', especificaciones text not null default '', observaciones text not null default '',
  autor uuid not null, fecha timestamptz not null default now(), firma text, firmado timestamptz);
create unique index if not exists odonto_borrador on app.odontogramas (paciente, tipo) where firmado is null;
create unique index if not exists odonto_inicial on app.odontogramas (paciente) where tipo = 'inicial';
create table if not exists app.atenciones (
  id uuid primary key default gen_random_uuid(), paciente uuid not null references app.pacientes, sede uuid not null references app.sedes,
  datos jsonb not null default '{}', autor uuid not null, fecha timestamptz not null default now(), firma text, firmado timestamptz);
create index if not exists atenciones_p on app.atenciones (paciente, fecha desc);
create table if not exists app.notas (
  id uuid primary key default gen_random_uuid(), atencion uuid not null references app.atenciones, texto text not null, autor uuid not null, firma text not null, fecha timestamptz not null default now());
create table if not exists app.tratamientos (
  id uuid primary key default gen_random_uuid(), paciente uuid not null references app.pacientes, pieza text not null default '', nombre text not null check (length(btrim(nombre)) between 2 and 160),
  precio numeric(10,2) not null check (precio >= 0), descuento numeric(5,2) not null default 0 check (descuento between 0 and 100),
  profesional uuid references app.profesionales, acepta boolean not null default false, origen text not null default 'plan' check (origen in ('plan','ortodoncia')),
  estado text not null default 'pendiente' check (estado in ('pendiente','en_proceso','terminado','anulado')), creado timestamptz not null default now(), terminado timestamptz);
create index if not exists tratamientos_p on app.tratamientos (paciente);
create table if not exists app.pagos (
  id uuid primary key default gen_random_uuid(), paciente uuid not null references app.pacientes, sede uuid not null references app.sedes,
  monto numeric(10,2) not null check (monto > 0), medio text not null check (medio in ('Efectivo','Yape o Plin','Tarjeta','Transferencia')),
  autor uuid not null, firma text not null, fecha timestamptz not null default now(), anulado timestamptz, anulado_por text, motivo text);
create index if not exists pagos_sede on app.pagos (sede, fecha);
create index if not exists pagos_p on app.pagos (paciente);
create table if not exists app.consentimientos (
  id uuid primary key default gen_random_uuid(), paciente uuid not null references app.pacientes, procedimiento text not null check (length(btrim(procedimiento)) between 3 and 200),
  puntos int[] not null default '{}', estado text not null default 'por_firmar' check (estado in ('por_firmar','firmado','no_acepta')), autor uuid not null, firma text not null,
  fecha timestamptz not null default now(), resuelto timestamptz);
create table if not exists app.ortodoncias (
  paciente uuid primary key references app.pacientes, tipo text not null, inicio date not null, meses int not null check (meses between 1 and 72),
  cuota numeric(10,2) not null check (cuota >= 0), profesional uuid references app.profesionales, activa boolean not null default true);
create table if not exists app.controles (
  id uuid primary key default gen_random_uuid(), paciente uuid not null references app.pacientes, fecha timestamptz not null default now(), arco_sup text not null, arco_inf text not null,
  higiene text not null, novedades text[] not null default '{}', nota text not null default '', semanas int not null, tratamiento uuid references app.tratamientos, autor uuid not null, firma text not null);
create index if not exists controles_p on app.controles (paciente, fecha desc);
create table if not exists app.imagenes (
  id uuid primary key default gen_random_uuid(), paciente uuid not null references app.pacientes, tipo text not null, nota text not null default '', mime text not null, datos bytea not null,
  autor uuid not null, firma text not null, fecha timestamptz not null default now(), oculta boolean not null default false);
create index if not exists imagenes_p on app.imagenes (paciente, fecha desc);
do $$ declare t text; begin foreach t in array array['profesionales','precios','pacientes','citas','espera','odontogramas','atenciones','notas','tratamientos','pagos','consentimientos','ortodoncias','controles','imagenes'] loop
  execute format('alter table app.%I enable row level security', t); end loop; end $$;

-- Lo firmado no se edita ni se borra.
create or replace function app.firmado_fijo() returns trigger language plpgsql set search_path = '' as $$ begin
  if old.firmado is not null then raise exception 'Lo firmado no se modifica'; end if;
  if tg_op = 'DELETE' then return old; end if; return new; end $$;
drop trigger if exists fijo on app.atenciones; create trigger fijo before update or delete on app.atenciones for each row execute function app.firmado_fijo();
drop trigger if exists fijo on app.odontogramas; create trigger fijo before update or delete on app.odontogramas for each row execute function app.firmado_fijo();
create or replace function app.sin_borrar() returns trigger language plpgsql set search_path = '' as $$ begin raise exception 'Este registro no se borra'; end $$;
do $$ declare t text; begin foreach t in array array['pagos','notas','controles','consentimientos','pacientes','imagenes'] loop
  execute format('drop trigger if exists sin_borrar on app.%I; create trigger sin_borrar before delete on app.%I for each row execute function app.sin_borrar()', t, t); end loop; end $$;

-- ===== Contactos que llegan desde la página web =====
alter table app.clinicas add column if not exists web text unique;
update app.clinicas set web = 'odontotrends' where nombre = 'Odontotrends' and web is null;
create table if not exists app.contactos (
  id uuid primary key default gen_random_uuid(), clinica uuid not null references app.clinicas, creado timestamptz not null default now(),
  nombre text not null check (length(nombre) between 2 and 120), telefono text not null check (telefono ~ '^[0-9]{8,15}$'), correo text not null default '' check (length(correo) <= 160),
  area text not null, motivo text not null default '' check (length(motivo) <= 80), sede uuid references app.sedes, dia text not null default '', horario text not null default '',
  caso text not null default '' check (length(caso) <= 1000), promo boolean not null default false, autorizo text not null, pagina text not null default '' check (length(pagina) <= 40),
  estado text not null default 'nuevo' check (estado in ('nuevo','contactado','agendado','no_responde','descartado')), nota text not null default '' check (length(nota) <= 1000),
  paciente uuid references app.pacientes, atendio uuid, atendido timestamptz);
create index if not exists contactos_clinica on app.contactos (clinica, creado desc);
alter table app.contactos enable row level security;
alter table app.contactos add column if not exists promo_baja timestamptz;
-- Texto exacto de cada versión de la política y de las casillas. No se modifica ni se borra.
create table if not exists app.politicas (version text primary key, autorizacion text not null, promociones text not null, politica text not null, huella text not null, registrada timestamptz not null default now());
alter table app.politicas enable row level security;
create or replace function app.politica_fija() returns trigger language plpgsql set search_path = '' as $$ begin raise exception 'Las versiones de la política no se modifican'; end $$;
drop trigger if exists fija on app.politicas; create trigger fija before update or delete on app.politicas for each row execute function app.politica_fija();
-- POLITICAS>
insert into app.politicas (version, autorizacion, promociones, politica, huella) values ('2026-12', 'Autorizo a ODONTOTRENDS S.A.C. a usar mis datos, incluido lo que cuento sobre mi salud, para coordinar mi cita, según la política de privacidad.', 'También quiero recibir consejos y promociones.', 'Política de privacidad
Versión 2026-12. Vigente desde el 31 de diciembre de 2026.
Quién es responsable de tus datos
ODONTOTRENDS S.A.C., con RUC 20607572713, clínica dental con sedes en Av. Angélica Gamarra 561, Los Olivos, y Av. Petit Thouars 1775, oficina 1002, Lince, Lima, Perú. Los datos del formulario de citas forman nuestro banco de datos "Contactos web", separado de las historias clínicas.
Qué datos pedimos
Son obligatorios el nombre, el celular, la sede y el motivo de tu cita. Son opcionales el correo, el horario que prefieres y lo que nos cuentes de tu caso. El motivo y tu caso pueden revelar información sobre tu salud, que es un dato sensible. Por eso te pedimos autorización expresa antes de guardarlos.
Si no das los datos obligatorios o tu autorización, no podemos registrar tu pedido en esta página, pero igual puedes pedir tu cita llamándonos o escribiéndonos por WhatsApp.
Para qué los usamos
Contactarte y coordinar tu cita.
Conocer, en cifras generales, qué tratamientos nos consultan y en qué sede.
Enviarte consejos y promociones, solo si marcaste esa casilla. Es una autorización aparte: puedes pedir tu cita sin darla.
No vendemos tus datos ni tomamos decisiones automáticas sobre ti con ellos.
Quién los recibe y dónde se guardan
Dentro de la clínica los ve solo personal autorizado, que entra con contraseña y un segundo código. Viajan cifrados. También intervienen estos proveedores, que están fuera del Perú:
Hetzner Online, que nos da el servidor donde se guardan. Está en Finlandia.
Vercel, que aloja esta página web. No recibe lo que escribes en el formulario.
WhatsApp, si decides enviarnos el mensaje. Se rige por sus propias condiciones.
Por cuánto tiempo
Si no llegas a ser paciente, borramos tu contacto a los 2 años, o antes si lo pides. Después de borrarlo conservamos hasta 2 años una constancia de que autorizaste y de que borramos tus datos, sin tu nombre, correo ni caso. Si te atiendes con nosotros, tu historia clínica se conserva según las normas de salud.
Tus derechos
Puedes pedir información sobre tus datos, verlos, corregirlos, borrarlos u oponerte a su uso. Es gratis. Escríbenos por WhatsApp al +51 914 897 120 o acércate a cualquiera de las sedes con tu documento de identidad. Respondemos en un máximo de 8 días hábiles si pides información, 20 si pides ver tus datos y 10 si pides corregirlos, borrarlos u oponerte.
También puedes retirar tu autorización cuando quieras, sin dar motivos. Lo atendemos en un máximo de 10 días hábiles:
Retirar mi autorización y borrar mis datos
Dejar de recibir promociones
Si no quedas conforme, puedes reclamar ante la Autoridad Nacional de Protección de Datos Personales del Ministerio de Justicia y Derechos Humanos.
Menores de edad
Las citas de niñas, niños y adolescentes las pide su madre, padre o tutor, con sus propios datos de contacto.
Cookies y medición
Solo si aceptas, usamos herramientas de Google que cuentan visitas y clics, y esa información puede procesarse fuera del Perú. Lo que escribes en el formulario no se envía a Google. Puedes cambiar tu elección con el botón "Cookies" al pie de la página principal.', 'cb7c5d105a9bbc662c8b4d59b697d462013476a143742b6e36dcb3083c383cd4') on conflict do nothing;
-- <POLITICAS
do $$ begin if not exists (select 1 from pg_constraint where conname = 'contactos_politica') then alter table app.contactos add constraint contactos_politica foreign key (autorizo) references app.politicas; end if; end $$;
-- Constancia de lo borrado: prueba la autorización sin guardar nombre, correo ni caso. El celular queda como huella irreconocible.
create table if not exists app.contactos_bajas (contacto uuid primary key, clinica uuid not null references app.clinicas, autorizo_en timestamptz not null, version text not null references app.politicas, promo boolean not null, huella text not null,
  motivo text not null check (motivo in ('pedido','error','plazo')), borrado timestamptz not null default now(), actor uuid);
alter table app.contactos_bajas enable row level security;
create table if not exists app.secretos (clinica uuid primary key references app.clinicas, sal text not null default gen_random_uuid()::text || gen_random_uuid()::text);
alter table app.secretos enable row level security;
insert into app.secretos (clinica) select id from app.clinicas on conflict do nothing;

-- ===== Autorización de datos del paciente, firmada en tablet =====
create table if not exists app.textos_paciente (version text primary key, texto text not null, casilla text not null, promociones text not null, huella text not null, registrada timestamptz not null default now());
alter table app.textos_paciente enable row level security;
drop trigger if exists fija on app.textos_paciente; create trigger fija before update or delete on app.textos_paciente for each row execute function app.politica_fija();
-- TEXTOS>
insert into app.textos_paciente (version, texto, casilla, promociones, huella) values ('2026-12', 'AUTORIZACIÓN PARA EL USO DE MIS DATOS PERSONALES
Responsable: ODONTOTRENDS S.A.C., con RUC 20607572713. Sedes: Av. Angélica Gamarra 561, Los Olivos, y Av. Petit Thouars 1775, oficina 1002, Lince, Lima, Perú. Banco de datos: Pacientes.
Qué datos: los de identificación y contacto, y los de salud que forman mi historia clínica, como antecedentes, diagnósticos, tratamientos, radiografías y fotos clínicas. Los datos de salud son datos sensibles.
Para qué: atenderme y llevar mi historia clínica; coordinar y recordarme mis citas por teléfono, WhatsApp o correo; y elaborar presupuestos, cobros y comprobantes. Mis fotos no se publican con esta autorización: para eso me pedirán otra.
Quién los ve: el personal autorizado de la clínica, con contraseña y un segundo código. Pueden entregarse a laboratorios, especialistas o autoridades solo cuando mi atención o la ley lo requieran.
Dónde se guardan: en un servidor de Hetzner Online ubicado en Finlandia. Mis datos salen del Perú para almacenarse allí y viajan cifrados. Los mensajes por WhatsApp se rigen también por las condiciones de ese servicio.
Por cuánto tiempo: mi historia clínica se conserva el tiempo que fijan las normas de salud, aunque retire esta autorización.
Es voluntario: si no firmo, la clínica me explicará cómo continuar mi atención. La autorización para promociones es aparte y no afecta mi atención.
Mis derechos: puedo pedir información, acceder a mis datos, corregirlos, pedir que se borren cuando la ley lo permita, oponerme a su uso o retirar esta autorización, gratis y sin dar motivos, en cualquiera de las sedes o por WhatsApp al +51 914 897 120. También puedo reclamar ante la Autoridad Nacional de Protección de Datos Personales.', 'He leído este documento, o me lo leyeron, y autorizo el uso de mis datos personales, incluidos los de salud, y que se guarden fuera del Perú, para los fines descritos.', 'Además, acepto recibir consejos y promociones de la clínica. (Opcional)', 'ee087f2d3c8557456f20ada9992ca68c857fff2c58472795e1b128fb68ae469b') on conflict do nothing;
-- <TEXTOS
create table if not exists app.autorizaciones (
  id uuid primary key default gen_random_uuid(), paciente uuid not null references app.pacientes, fecha timestamptz not null default now(), version text not null references app.textos_paciente,
  promo boolean not null, firmante text not null check (length(firmante) between 3 and 160), documento text not null check (length(documento) between 3 and 30), parentesco text not null default '' check (length(parentesco) <= 60),
  imagen text not null check (length(imagen) between 500 and 200000 and imagen ~ '^data:image/png;base64,[A-Za-z0-9+/]+=*$'), sede uuid not null references app.sedes, testigo uuid not null, testigo_nombre text not null, huella text not null,
  retirada timestamptz, retiro_por text, retiro_alcance text check (retiro_alcance in ('todo','promo')));
create index if not exists autorizaciones_paciente on app.autorizaciones (paciente, fecha desc);
alter table app.autorizaciones enable row level security;
-- Sellada: después de firmar solo se puede anotar el retiro, una vez por alcance.
create or replace function app.autorizacion_sellada() returns trigger language plpgsql set search_path = '' as $$ begin
  if tg_op = 'DELETE' then raise exception 'Una autorización firmada no se borra'; end if;
  if (to_jsonb(new) - '{retirada,retiro_por,retiro_alcance}'::text[]) is distinct from (to_jsonb(old) - '{retirada,retiro_por,retiro_alcance}'::text[]) or old.retiro_alcance = 'todo' then raise exception 'Una autorización firmada no se modifica'; end if;
  return new; end $$;
drop trigger if exists sellada on app.autorizaciones; create trigger sellada before update or delete on app.autorizaciones for each row execute function app.autorizacion_sellada();

-- ===== Ayudas =====
create or replace function app.puede(c uuid, r text[], s uuid default null) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from app.miembros m where m.usuario = app.yo() and m.clinica = c and m.rol = any(r) and (s is null or m.sede is null or m.sede = s)) $$;
create or replace function app.exigir(c uuid, r text[], s uuid default null) returns uuid language plpgsql stable security definer set search_path = '' as $$
declare u uuid := app.exigir_sesion(); begin
  if c is null or not app.puede(c, r, s) then raise exception 'Tu rol no permite hacer esto' using errcode = '42501'; end if; return u; end $$;
create or replace function app.todos() returns text[] language sql immutable set search_path = '' as $$ select '{admin_clinica,admin_sede,recepcion,asistente,odontologo,caja}'::text[] $$;
create or replace function app.clinica_de(p uuid) returns uuid language sql stable security definer set search_path = '' as $$ select clinica from app.pacientes where id = p $$;
create or replace function app.sede_en(c uuid, s uuid) returns uuid language plpgsql stable security definer set search_path = '' as $$ begin
  if not exists (select 1 from app.sedes where id = s and clinica = c and activa) then raise exception 'Elige una sede'; end if; return s; end $$;
create or replace function app.prof_en(c uuid, p uuid) returns uuid language plpgsql stable security definer set search_path = '' as $$ begin
  if p is not null and not exists (select 1 from app.profesionales where id = p and clinica = c) then raise exception 'Elige un profesional de la clínica'; end if; return p; end $$;
create or replace function app.firma(u uuid) returns text language sql stable security definer set search_path = '' as $$
  select p.nombre || coalesce((select case when x.cop <> '' then ', COP ' || x.cop else '' end || case when x.rne <> '' then ', RNE ' || x.rne else '' end from app.profesionales x where x.usuario = u and x.activo limit 1), '') from app.perfiles p where p.id = u $$;
create or replace function app.anotar_p(a text, p uuid, d jsonb default '{}') returns void language sql security definer set search_path = '' as $$
  insert into app.auditoria (actor, clinica, paciente, accion, detalle, ip) values (app.yo(), app.clinica_de(p), p, a, d, nullif(current_setting('request.headers', true), '')::jsonb->>'x-real-ip') $$;
create or replace function app.plano(t text) returns text language sql immutable set search_path = '' as $$ select translate(lower(t), 'áéíóúüñ', 'aeiouun') $$;
create or replace function app.corto(d jsonb) returns jsonb language plpgsql immutable set search_path = '' as $$ begin
  if jsonb_typeof(d) is distinct from 'object' then raise exception 'Datos no válidos'; end if;
  if octet_length(d::text) > 150000 then raise exception 'El texto es demasiado largo'; end if; return d; end $$;
create or replace function app.hoy() returns date language sql stable set search_path = '' as $$ select (now() at time zone 'America/Lima')::date $$;
create or replace function app.dia(t timestamptz) returns date language sql stable set search_path = '' as $$ select (t at time zone 'America/Lima')::date $$;
create or replace function app.neto(t app.tratamientos) returns numeric language sql immutable set search_path = '' as $$ select round(t.precio * (1 - t.descuento / 100), 2) $$;
create or replace function app.cuenta(p uuid) returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('pagado', (select coalesce(sum(monto), 0) from app.pagos where paciente = p and anulado is null),
    'hecho', (select coalesce(sum(app.neto(t)), 0) from app.tratamientos t where paciente = p and estado = 'terminado'),
    'total', (select coalesce(sum(app.neto(t)), 0) from app.tratamientos t where paciente = p and estado <> 'anulado' and (acepta or estado = 'terminado'))) $$;

-- ===== Clínica: profesionales y precios =====
create or replace function api.config(d jsonb) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare c uuid := (d->>'clinica')::uuid; begin perform app.exigir(c, app.todos());
  return jsonb_build_object('hoy', app.hoy(),
    'profesionales', (select coalesce(jsonb_agg(to_jsonb(p) - 'clinica' order by p.nombre), '[]') from app.profesionales p where p.clinica = c),
    'precios', (select coalesce(jsonb_agg(to_jsonb(p) - 'clinica' order by p.orden, p.nombre), '[]') from app.precios p where p.clinica = c)); end $$;
create or replace function api.profesional_guardar(d jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare c uuid := (d->>'clinica')::uuid; i uuid := (d->>'id')::uuid; ss uuid[]; us uuid := (nullif(d->>'usuario', ''))::uuid; begin perform app.exigir(c, '{admin_clinica}');
  select array_agg(app.sede_en(c, x::uuid)) into ss from jsonb_array_elements_text(d->'sedes') x;
  if ss is null then raise exception 'Elige al menos una sede'; end if;
  if us is not null and not exists (select 1 from app.miembros where usuario = us and clinica = c) then raise exception 'Ese usuario no es de la clínica'; end if;
  if i is null then insert into app.profesionales (clinica, nombre, especialidad, cop, rne, usuario, sedes) values (c, btrim(d->>'nombre'), coalesce(d->>'especialidad', ''), coalesce(d->>'cop', ''), coalesce(d->>'rne', ''), us, ss) returning id into i;
  else update app.profesionales set nombre = btrim(d->>'nombre'), especialidad = coalesce(d->>'especialidad', ''), cop = coalesce(d->>'cop', ''), rne = coalesce(d->>'rne', ''), usuario = us, sedes = ss, activo = coalesce((d->>'activo')::boolean, true) where id = i and clinica = c;
    if not found then raise exception 'No existe ese profesional'; end if; end if;
  perform app.anotar('profesional_guardado', c, null, jsonb_build_object('nombre', d->>'nombre')); end $$;
create or replace function api.precio_guardar(d jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare c uuid := (d->>'clinica')::uuid; i uuid := (d->>'id')::uuid; n numeric := (nullif(d->>'precio', ''))::numeric; antes numeric; begin perform app.exigir(c, '{admin_clinica}');
  if exists (select 1 from app.precios where clinica = c and lower(nombre) = lower(btrim(d->>'nombre')) and id is distinct from i) then raise exception 'Ya hay un tratamiento con ese nombre'; end if;
  if i is null then insert into app.precios (clinica, nombre, area, unidad, precio) values (c, btrim(d->>'nombre'), coalesce(d->>'area', ''), coalesce(d->>'unidad', ''), n);
  else select precio into antes from app.precios where id = i and clinica = c; if not found then raise exception 'No existe ese precio'; end if;
    update app.precios set nombre = btrim(d->>'nombre'), area = coalesce(d->>'area', ''), unidad = coalesce(d->>'unidad', ''), precio = n, activo = coalesce((d->>'activo')::boolean, true) where id = i; end if;
  perform app.anotar('precio_guardado', c, null, jsonb_build_object('nombre', d->>'nombre', 'antes', antes, 'precio', n)); end $$;

-- ===== Pacientes e historia =====
create or replace function api.pacientes(d jsonb) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare c uuid := (d->>'clinica')::uuid; q text := replace(replace(replace(app.plano(btrim(coalesce(d->>'q', ''))), '\', ''), '%', ''), '_', ''); begin perform app.exigir(c, app.todos());
  return (select coalesce(jsonb_agg(x), '[]') from (select p.id, p.nombre, p.tipo_doc, p.doc, p.telefono, p.nacimiento from app.pacientes p
    where p.clinica = c and (q = '' or app.plano(p.nombre) like '%' || replace(q, ' ', '%') || '%' or lower(p.doc) like q || '%' or (q ~ '^[0-9]{4,}$' and p.telefono like '%' || q || '%'))
    order by case when q = '' then p.creado end desc, p.nombre limit 30) x); end $$;
create or replace function api.paciente_guardar(d jsonb) returns uuid language plpgsql security definer set search_path = '' as $$
declare i uuid := (d->>'id')::uuid; c uuid := coalesce(app.clinica_de(i), (d->>'clinica')::uuid); nac date; dc text := upper(regexp_replace(coalesce(d->>'doc', ''), '\s', '', 'g')); ex jsonb := app.corto(coalesce(d->'datos', '{}')); sr uuid := (nullif(d->>'sede_registro', ''))::uuid; hi text := coalesce(d->>'historia', ''); begin
  perform app.exigir(c, '{admin_clinica,admin_sede,recepcion,asistente,odontologo}');
  if sr is not null and not exists (select 1 from app.sedes where id = sr and clinica = c) then raise exception 'Elige una sede de la clínica'; end if;
  if i is null and (sr is null or hi = '') then raise exception 'Indica la sede de registro y si tiene historia clínica'; end if;
  if i is not null and not exists (select 1 from app.pacientes where id = i) then raise exception 'No existe ese paciente'; end if;
  nac := nullif(d->>'nacimiento', '')::date;
  if nac > app.hoy() then raise exception 'La fecha de nacimiento no puede ser futura'; end if;
  if d->>'tipo_doc' = 'DNI' and dc !~ '^[0-9]{8}$' then raise exception 'El DNI debe tener 8 números'; end if;
  if d->>'tipo_doc' = 'Sin documento' then dc := coalesce((select doc from app.pacientes where id = i and tipo_doc = 'Sin documento'), 'SD-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8))); end if;
  if dc = '' then raise exception 'Escribe el número de documento'; end if;
  if nac > app.hoy() - interval '18 years' and coalesce(btrim(ex->>'resp_nombre'), '') = '' then raise exception 'Es menor de edad: escribe el nombre del responsable'; end if;
  if exists (select 1 from app.pacientes where clinica = c and tipo_doc = d->>'tipo_doc' and doc = dc and id is distinct from i) then raise exception 'Ya hay un paciente con ese documento'; end if;
  if i is null then insert into app.pacientes (clinica, tipo_doc, doc, nombre, nacimiento, telefono, datos, sede_registro, historia) values (c, d->>'tipo_doc', dc, btrim(d->>'nombre'), nac, coalesce(d->>'telefono', ''), ex, sr, hi) returning id into i;
    perform app.anotar_p('paciente_creado', i);
  else update app.pacientes set tipo_doc = d->>'tipo_doc', doc = dc, nombre = btrim(d->>'nombre'), nacimiento = nac, telefono = coalesce(d->>'telefono', ''), datos = ex, sede_registro = sr, historia = hi where id = i;
    perform app.anotar_p('filiacion_editada', i); end if;
  return i; end $$;
-- Lista completa con filtros: sede de registro, historia clínica y datos por revisar.
create or replace function api.padron(d jsonb) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare c uuid := (d->>'clinica')::uuid; q text := replace(replace(replace(app.plano(btrim(coalesce(d->>'q', ''))), '\', ''), '%', ''), '_', ''); s text := coalesce(d->>'sede', ''); hi text := coalesce(d->>'historia', ''); rv boolean := coalesce((d->>'revisar')::boolean, false); sa boolean := coalesce((d->>'sin_autorizar')::boolean, false); n int := greatest(0, coalesce((d->>'desde')::int, 0)); begin perform app.exigir(c, app.todos());
  return (with f as (select p.* from app.pacientes p where p.clinica = c
      and (q = '' or app.plano(p.nombre) like '%' || replace(q, ' ', '%') || '%' or lower(p.doc) like q || '%' or (q ~ '^[0-9]{4,}$' and p.telefono like '%' || q || '%'))
      and (s = '' or (s = 'sin' and p.sede_registro is null) or p.sede_registro::text = s) and (hi = '' or (hi = 'sin' and p.historia = '') or p.historia = hi) and (not rv or coalesce(p.datos->>'revisar', '') <> '') and (not sa or not exists (select 1 from app.autorizaciones z where z.paciente = p.id and z.retiro_alcance is distinct from 'todo')))
    select jsonb_build_object('total', (select count(*) from f), 'lista', (select coalesce(jsonb_agg(x), '[]') from (select f.id, f.nombre, f.tipo_doc, f.doc, f.telefono, f.nacimiento, f.historia, z.nombre sede, coalesce(f.datos->>'revisar', '') <> '' revisar from f left join app.sedes z on z.id = f.sede_registro order by app.plano(f.nombre), f.id limit 50 offset n) x))); end $$;

-- Carga masiva desde Excel. Omite a quien ya existe; se puede repetir sin duplicar.
create or replace function api.pacientes_importar(d jsonb) returns jsonb language plpgsql security definer set search_path = '' as $$
declare c uuid := (d->>'clinica')::uuid; f jsonb; nuevos int := 0; ya int := 0; malos jsonb := '[]'; td text; dc text; nom text; nac date; tel text; sr uuid; x jsonb; begin
  perform app.exigir(c, '{admin_clinica}');
  if jsonb_typeof(d->'filas') is distinct from 'array' or jsonb_array_length(d->'filas') > 200 then raise exception 'Datos no válidos'; end if;
  for f in select * from jsonb_array_elements(d->'filas') loop begin
    td := coalesce(nullif(btrim(f->>'tipo_doc'), ''), 'Sin documento'); dc := upper(regexp_replace(coalesce(f->>'doc', ''), '\s', '', 'g')); nom := regexp_replace(btrim(coalesce(f->>'nombre', '')), '\s+', ' ', 'g');
    nac := (nullif(f->>'nacimiento', ''))::date; tel := left(coalesce(btrim(f->>'telefono'), ''), 30); x := app.corto(coalesce(f->'datos', '{}')); sr := null;
    if length(nom) < 3 then raise exception 'Falta el nombre'; end if;
    if nac > app.hoy() then raise exception 'La fecha de nacimiento es futura'; end if;
    if coalesce(f->>'sede', '') <> '' then select id into sr from app.sedes where clinica = c and app.plano(nombre) = app.plano(btrim(f->>'sede')); if sr is null then raise exception 'No existe la sede %', f->>'sede'; end if; end if;
    if td = 'DNI' and dc !~ '^[0-9]{8}$' then raise exception 'El DNI debe tener 8 números'; end if;
    if td <> 'Sin documento' and dc = '' then raise exception 'Falta el número de documento'; end if;
    if (td <> 'Sin documento' and exists (select 1 from app.pacientes p where p.clinica = c and p.tipo_doc = td and p.doc = dc))
       or (td = 'Sin documento' and exists (select 1 from app.pacientes p where p.clinica = c and app.plano(p.nombre) = app.plano(nom) and p.nacimiento is not distinct from nac and p.telefono = tel)) then ya := ya + 1; continue; end if;
    if td = 'Sin documento' then dc := 'SD-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8)); end if;
    insert into app.pacientes (clinica, tipo_doc, doc, nombre, nacimiento, telefono, datos, sede_registro, historia) values (c, td, dc, nom, nac, tel, x, sr, coalesce(f->>'historia', ''));
    nuevos := nuevos + 1;
  exception when others then malos := malos || jsonb_build_object('fila', f->>'fila', 'nombre', left(coalesce(f->>'nombre', ''), 80), 'error', case when sqlstate = 'P0001' then sqlerrm else 'Algún dato no es válido' end); end; end loop;
  perform app.anotar('pacientes_importados', c, null, jsonb_build_object('nuevos', nuevos, 'ya_estaban', ya, 'con_error', jsonb_array_length(malos)));
  return jsonb_build_object('nuevos', nuevos, 'ya', ya, 'malos', malos); end $$;
create or replace function api.antecedentes_guardar(d jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare i uuid := (d->>'paciente')::uuid; a jsonb; begin perform app.exigir(app.clinica_de(i), '{odontologo,asistente}');
  select jsonb_build_object('alergias', alergias, 'antecedentes', antecedentes) into a from app.pacientes where id = i;
  update app.pacientes set alergias = left(coalesce(btrim(d->>'alergias'), ''), 500), antecedentes = app.corto(d->'antecedentes') where id = i;
  perform app.anotar_p('antecedentes_editados', i, jsonb_build_object('antes', a)); end $$;

create or replace function api.historia(d jsonb) returns jsonb language plpgsql security definer set search_path = '' as $$
declare i uuid := (d->>'paciente')::uuid; c uuid := app.clinica_de(i); u uuid := app.exigir(c, app.todos()); cl boolean := app.puede(c, '{admin_clinica,odontologo,asistente}'); r jsonb; begin
  if not exists (select 1 from app.auditoria where paciente = i and actor = u and accion = 'historia_vista' and fecha > now() - interval '30 minutes') then perform app.anotar_p('historia_vista', i); end if;
  select jsonb_build_object('p', to_jsonb(p) - 'clinica' - case when cl then '' else 'antecedentes' end - case when app.puede(c, '{admin_clinica,admin_sede,recepcion,asistente,odontologo}') then '' else 'alergias' end, 'puede', jsonb_build_object('clinico', cl,
      'firma', app.puede(c, '{odontologo}'), 'asiste', app.puede(c, '{odontologo,asistente}'), 'filia', app.puede(c, '{admin_clinica,admin_sede,recepcion,asistente,odontologo}'),
      'presupuesta', app.puede(c, '{admin_clinica,admin_sede,recepcion,odontologo}'), 'cobra', app.puede(c, '{admin_clinica,caja}'), 'anula', app.puede(c, '{admin_clinica,admin_sede}')),
    'cuenta', app.cuenta(i),
    'tratamientos', (select coalesce(jsonb_agg(to_jsonb(t) || jsonb_build_object('neto', app.neto(t), 'prof', x.nombre) order by t.creado), '[]') from app.tratamientos t left join app.profesionales x on x.id = t.profesional where t.paciente = i and t.estado <> 'anulado'),
    'pagos', (select coalesce(jsonb_agg(jsonb_build_object('id', g.id, 'fecha', g.fecha, 'monto', g.monto, 'medio', g.medio, 'firma', g.firma, 'sede', s.nombre, 'anulado', g.anulado, 'anulado_por', g.anulado_por, 'motivo', g.motivo) order by g.fecha desc), '[]') from app.pagos g join app.sedes s on s.id = g.sede where g.paciente = i),
    'citas', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'inicio', a.inicio, 'motivo', a.motivo, 'estado', a.estado, 'prof', x.nombre, 'sede', s.nombre) order by a.inicio desc), '[]') from (select * from app.citas where paciente = i order by inicio desc limit 30) a join app.profesionales x on x.id = a.profesional join app.sedes s on s.id = a.sede))
    into r from app.pacientes p where p.id = i;
  if cl then r := r || jsonb_build_object(
    'odontogramas', (select coalesce(jsonb_agg(to_jsonb(o) || jsonb_build_object('autor', f.nombre) order by o.fecha), '[]') from app.odontogramas o join app.perfiles f on f.id = o.autor where o.paciente = i),
    'atenciones', (select coalesce(jsonb_agg(to_jsonb(a) || jsonb_build_object('mia', a.autor = u, 'autor', f.nombre, 'sede_nombre', s.nombre, 'notas', (select coalesce(jsonb_agg(jsonb_build_object('texto', n.texto, 'firma', n.firma, 'fecha', n.fecha) order by n.fecha), '[]') from app.notas n where n.atencion = a.id)) order by a.fecha desc), '[]')
       from app.atenciones a join app.perfiles f on f.id = a.autor join app.sedes s on s.id = a.sede where a.paciente = i and (a.firmado is not null or a.autor = u)),
    'consentimientos', (select coalesce(jsonb_agg(to_jsonb(k) - 'autor' order by k.fecha desc), '[]') from app.consentimientos k where k.paciente = i),
    'ortodoncia', (select to_jsonb(o) || jsonb_build_object('prof', x.nombre) from app.ortodoncias o left join app.profesionales x on x.id = o.profesional where o.paciente = i),
    'controles', (select coalesce(jsonb_agg(to_jsonb(k) - 'autor' order by k.fecha desc), '[]') from app.controles k where k.paciente = i),
    'imagenes', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'tipo', m.tipo, 'nota', m.nota, 'fecha', m.fecha, 'firma', m.firma) order by m.fecha desc), '[]') from app.imagenes m where m.paciente = i and not m.oculta),
    'vistas', (select coalesce(jsonb_agg(v), '[]') from (select a.fecha, a.accion, f.nombre from app.auditoria a left join app.perfiles f on f.id = a.actor where a.paciente = i order by a.id desc limit 15) v)); end if;
  return r; end $$;

create or replace function api.odontograma_guardar(d jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare i uuid := (d->>'paciente')::uuid; u uuid := app.exigir(app.clinica_de(i), '{odontologo,asistente}'); t text := d->>'tipo'; f boolean := coalesce((d->>'firmar')::boolean, false); k uuid; begin
  if f then perform app.exigir(app.clinica_de(i), '{odontologo}'); end if;
  if t = 'inicial' and exists (select 1 from app.odontogramas where paciente = i and tipo = t and firmado is not null) then raise exception 'El odontograma inicial ya está firmado y no se modifica'; end if;
  if t = 'evolucion' and not exists (select 1 from app.odontogramas where paciente = i and tipo = 'inicial' and firmado is not null) then raise exception 'Primero firma el odontograma inicial'; end if;
  select id into k from app.odontogramas where paciente = i and tipo = t and firmado is null for update;
  if k is null then insert into app.odontogramas (paciente, tipo, autor) values (i, t, u) returning id into k; end if;
  update app.odontogramas set datos = app.corto(d->'datos'), especificaciones = left(coalesce(d->>'especificaciones', ''), 4000), observaciones = left(coalesce(d->>'observaciones', ''), 4000), autor = u, fecha = now(),
    firma = case when f then app.firma(u) end, firmado = case when f then now() end where id = k;
  perform app.anotar_p(case when f then 'odontograma_firmado' else 'odontograma_guardado' end, i, jsonb_build_object('tipo', t)); end $$;

create or replace function api.atencion_guardar(d jsonb) returns uuid language plpgsql security definer set search_path = '' as $$
declare i uuid := (d->>'paciente')::uuid; c uuid := app.clinica_de(i); s uuid := app.sede_en(c, (d->>'sede')::uuid); u uuid := app.exigir(c, '{odontologo}', s); a uuid := (d->>'id')::uuid; f boolean := coalesce((d->>'firmar')::boolean, false); begin
  if a is null then insert into app.atenciones (paciente, sede, autor) values (i, s, u) returning id into a;
  elsif not exists (select 1 from app.atenciones where id = a and paciente = i and autor = u and firmado is null) then raise exception 'Solo quien creó el borrador puede editarlo'; end if;
  if f and (coalesce(btrim(d#>>'{datos,motivo}'), '') = '' or coalesce(jsonb_array_length(d#>'{datos,dx}'), 0) = 0) then raise exception 'Para firmar faltan el motivo de consulta y al menos un diagnóstico'; end if;
  update app.atenciones set datos = app.corto(d->'datos'), sede = s, fecha = now(), firma = case when f then app.firma(u) end, firmado = case when f then now() end where id = a;
  perform app.anotar_p(case when f then 'atencion_firmada' else 'atencion_guardada' end, i); return a; end $$;
create or replace function api.nota_agregar(d jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare a app.atenciones; u uuid; begin select * into a from app.atenciones where id = (d->>'atencion')::uuid; u := app.exigir(app.clinica_de(a.paciente), '{odontologo}');
  if a.firmado is null then raise exception 'La atención todavía es un borrador'; end if;
  if length(btrim(coalesce(d->>'texto', ''))) not between 3 and 4000 then raise exception 'Escribe la nota'; end if;
  insert into app.notas (atencion, texto, autor, firma) values (a.id, btrim(d->>'texto'), u, app.firma(u)); perform app.anotar_p('nota_agregada', a.paciente); end $$;

create or replace function api.tratamiento_guardar(d jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare i uuid := (d->>'paciente')::uuid; c uuid := app.clinica_de(i); k uuid := (d->>'id')::uuid; t app.tratamientos; begin
  if k is null then perform app.exigir(c, '{odontologo}');
    insert into app.tratamientos (paciente, pieza, nombre, precio, profesional) values (i, left(coalesce(d->>'pieza', ''), 20), btrim(d->>'nombre'), (d->>'precio')::numeric, app.prof_en(c, (nullif(d->>'profesional', ''))::uuid));
    perform app.anotar_p('tratamiento_agregado', i, jsonb_build_object('nombre', d->>'nombre', 'precio', d->>'precio')); return; end if;
  select * into t from app.tratamientos where id = k and paciente = i for update;
  if not found then raise exception 'No existe ese tratamiento'; end if;
  if d ? 'acepta' then perform app.exigir(c, '{admin_clinica,admin_sede,recepcion,odontologo}');
    if t.estado <> 'pendiente' then raise exception 'Ese tratamiento ya empezó'; end if;
    update app.tratamientos set acepta = (d->>'acepta')::boolean where id = k; end if;
  if d ? 'estado' then perform app.exigir(c, case when d->>'estado' = 'anulado' then '{odontologo,admin_clinica}'::text[] else '{odontologo}'::text[] end);
    if t.estado = 'terminado' and not app.puede(c, '{admin_clinica}') then raise exception 'Un tratamiento terminado solo lo corrige el administrador de la clínica' using errcode = '42501'; end if;
    update app.tratamientos set estado = d->>'estado', acepta = case when d->>'estado' in ('en_proceso','terminado') then true else acepta end, terminado = case when d->>'estado' = 'terminado' then now() end where id = k; end if;
  perform app.anotar_p('tratamiento_cambiado', i, jsonb_build_object('nombre', t.nombre, 'antes', t.estado) || (d - 'paciente' - 'id')); end $$;
create or replace function api.presupuesto_ajustar(d jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare i uuid := (d->>'paciente')::uuid; c uuid := app.clinica_de(i); begin perform app.exigir(c, '{admin_clinica,admin_sede,odontologo}');
  if d ? 'descuento' then update app.tratamientos set descuento = (d->>'descuento')::numeric where paciente = i and origen = 'plan' and estado = 'pendiente'; end if;
  if (d->>'actualizar')::boolean then update app.tratamientos t set precio = p.precio from app.precios p where p.clinica = c and p.nombre = t.nombre and p.precio is not null and t.paciente = i and t.origen = 'plan' and t.estado = 'pendiente' and not t.acepta; end if;
  perform app.anotar_p('presupuesto_ajustado', i, d - 'paciente'); end $$;
create or replace function api.alta_basica(d jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare i uuid := (d->>'paciente')::uuid; begin perform app.exigir(app.clinica_de(i), '{odontologo}');
  if exists (select 1 from app.tratamientos where paciente = i and origen = 'plan' and acepta and estado in ('pendiente','en_proceso')) then raise exception 'Todavía hay tratamientos aceptados sin terminar'; end if;
  update app.pacientes set alta_basica = app.hoy() where id = i; perform app.anotar_p('alta_basica', i); end $$;
create or replace function api.consentimiento_guardar(d jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare i uuid := (d->>'paciente')::uuid; u uuid := app.exigir(app.clinica_de(i), '{odontologo}'); k uuid := (d->>'id')::uuid; begin
  if k is null then
    if (select count(distinct x) from jsonb_array_elements_text(d->'puntos') x where x in ('0','1','2','3')) < 4 then raise exception 'Faltan puntos por explicar al paciente'; end if;
    insert into app.consentimientos (paciente, procedimiento, puntos, autor, firma) values (i, btrim(d->>'procedimiento'), '{0,1,2,3}', u, app.firma(u));
  else update app.consentimientos set estado = d->>'estado', resuelto = now() where id = k and paciente = i and estado = 'por_firmar';
    if not found then raise exception 'Ese consentimiento ya se cerró'; end if; end if;
  perform app.anotar_p('consentimiento', i, d - 'paciente'); end $$;

create or replace function api.pago_registrar(d jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare i uuid := (d->>'paciente')::uuid; c uuid := app.clinica_de(i); s uuid := app.sede_en(c, (d->>'sede')::uuid); u uuid := app.exigir(c, '{admin_clinica,caja}', s); begin
  insert into app.pagos (paciente, sede, monto, medio, autor, firma) values (i, s, (d->>'monto')::numeric, d->>'medio', u, app.firma(u));
  perform app.anotar_p('pago_registrado', i, jsonb_build_object('monto', d->>'monto', 'medio', d->>'medio')); end $$;
create or replace function api.pago_anular(d jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare g app.pagos; u uuid; begin select * into g from app.pagos where id = (d->>'id')::uuid for update; u := app.exigir(app.clinica_de(g.paciente), '{admin_clinica,admin_sede}', g.sede);
  if g.anulado is not null then raise exception 'Ese pago ya está anulado'; end if;
  if length(btrim(coalesce(d->>'motivo', ''))) < 5 then raise exception 'Escribe el motivo de la anulación'; end if;
  update app.pagos set anulado = now(), anulado_por = app.firma(u), motivo = btrim(d->>'motivo') where id = g.id;
  perform app.anotar_p('pago_anulado', g.paciente, jsonb_build_object('monto', g.monto, 'motivo', d->>'motivo')); end $$;

create or replace function api.ortodoncia_guardar(d jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare i uuid := (d->>'paciente')::uuid; c uuid := app.clinica_de(i); begin perform app.exigir(c, '{odontologo}');
  insert into app.ortodoncias (paciente, tipo, inicio, meses, cuota, profesional, activa) values (i, left(d->>'tipo', 80), (d->>'inicio')::date, (d->>'meses')::int, (d->>'cuota')::numeric, app.prof_en(c, (nullif(d->>'profesional', ''))::uuid), coalesce((d->>'activa')::boolean, true))
    on conflict (paciente) do update set tipo = excluded.tipo, inicio = excluded.inicio, meses = excluded.meses, cuota = excluded.cuota, profesional = excluded.profesional, activa = excluded.activa;
  perform app.anotar_p('ortodoncia_guardada', i, d - 'paciente'); end $$;
create or replace function api.control_registrar(d jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare i uuid := (d->>'paciente')::uuid; u uuid := app.exigir(app.clinica_de(i), '{odontologo}'); o app.ortodoncias; t uuid; nov text[]; begin
  select * into o from app.ortodoncias where paciente = i and activa for update; if not found then raise exception 'Este paciente no tiene un tratamiento de ortodoncia activo'; end if;
  if exists (select 1 from app.controles where paciente = i and app.dia(fecha) = app.hoy()) then raise exception 'Ya registraste el control de hoy'; end if;
  select coalesce(array_agg(left(x, 80)), '{}') into nov from jsonb_array_elements_text(coalesce(d->'novedades', '[]')) x;
  if o.cuota > 0 then insert into app.tratamientos (paciente, nombre, precio, profesional, acepta, origen, estado, terminado) values (i, 'Control de ortodoncia', o.cuota, o.profesional, true, 'ortodoncia', 'terminado', now()) returning id into t; end if;
  insert into app.controles (paciente, arco_sup, arco_inf, higiene, novedades, nota, semanas, tratamiento, autor, firma)
    values (i, left(d->>'arco_sup', 60), left(d->>'arco_inf', 60), left(d->>'higiene', 20), nov, left(coalesce(d->>'nota', ''), 2000), (d->>'semanas')::int, t, u, app.firma(u));
  perform app.anotar_p('control_ortodoncia', i); end $$;

create or replace function api.imagen_subir(d jsonb) returns uuid language plpgsql security definer set search_path = '' as $$
declare i uuid := (d->>'paciente')::uuid; u uuid := app.exigir(app.clinica_de(i), '{odontologo,asistente}'); b bytea := decode(d->>'datos', 'base64'); m text; k uuid; begin
  if octet_length(b) > 3000000 then raise exception 'La imagen es demasiado grande'; end if;
  m := case when substr(b, 1, 3) = '\xffd8ff' then 'image/jpeg' when substr(b, 1, 4) = '\x89504e47' then 'image/png' end;
  if m is null then raise exception 'Sube una foto en formato JPG o PNG'; end if;
  insert into app.imagenes (paciente, tipo, nota, mime, datos, autor, firma) values (i, left(d->>'tipo', 60), left(coalesce(d->>'nota', ''), 300), m, b, u, app.firma(u)) returning id into k;
  perform app.anotar_p('imagen_subida', i, jsonb_build_object('tipo', d->>'tipo')); return k; end $$;
create or replace function api.imagen(d jsonb) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare m app.imagenes; begin select * into m from app.imagenes where id = (d->>'id')::uuid and not oculta; perform app.exigir(app.clinica_de(m.paciente), '{admin_clinica,odontologo,asistente}');
  return jsonb_build_object('src', 'data:' || m.mime || ';base64,' || replace(encode(m.datos, 'base64'), E'\n', '')); end $$;
create or replace function api.imagen_ocultar(d jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare p uuid; begin select paciente into p from app.imagenes where id = (d->>'id')::uuid; perform app.exigir(app.clinica_de(p), '{odontologo}');
  update app.imagenes set oculta = true where id = (d->>'id')::uuid; perform app.anotar_p('imagen_retirada', p, jsonb_build_object('id', d->>'id')); end $$;

-- ===== Agenda =====
create or replace function api.agenda(d jsonb) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare c uuid := (d->>'clinica')::uuid; s uuid := app.sede_en(c, (d->>'sede')::uuid); f date := (d->>'dia')::date; begin perform app.exigir(c, app.todos(), s);
  return jsonb_build_object('citas', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'prof', a.profesional, 'paciente', a.paciente, 'nombre', coalesce(p.nombre, a.nombre), 'telefono', coalesce(nullif(p.telefono, ''), a.telefono),
      'hora', to_char(a.inicio at time zone 'America/Lima', 'HH24:MI'), 'minutos', a.minutos, 'motivo', a.motivo, 'nota', a.nota, 'estado', a.estado, 'recordada', a.recordada, 'alergias', case when p.alergias <> '' and app.puede(c, '{admin_clinica,admin_sede,recepcion,asistente,odontologo}') then p.alergias end) order by a.inicio), '[]')
      from app.citas a left join app.pacientes p on p.id = a.paciente where a.sede = s and a.inicio >= f::timestamp at time zone 'America/Lima' and a.inicio < (f + 1)::timestamp at time zone 'America/Lima' and a.estado <> 'cancelada'),
    'espera', (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'paciente', e.paciente, 'nombre', coalesce(p.nombre, e.nombre), 'telefono', coalesce(nullif(p.telefono, ''), e.telefono), 'motivo', e.motivo, 'minutos', e.minutos) order by e.creado), '[]') from app.espera e left join app.pacientes p on p.id = e.paciente where e.sede = s and e.activa)); end $$;
create or replace function api.cita_guardar(d jsonb) returns uuid language plpgsql security definer set search_path = '' as $$
declare i uuid := (d->>'id')::uuid; c uuid := (d->>'clinica')::uuid; s uuid := app.sede_en(c, (d->>'sede')::uuid); p uuid := (nullif(d->>'paciente', ''))::uuid; r uuid := app.prof_en(c, (d->>'prof')::uuid); ini timestamptz := ((d->>'dia') || ' ' || (d->>'hora'))::timestamp at time zone 'America/Lima'; n int := (d->>'minutos')::int; begin
  perform app.exigir(c, '{admin_clinica,admin_sede,recepcion,asistente,odontologo}', s);
  if r is null then raise exception 'Elige un profesional'; end if;
  if p is not null and app.clinica_de(p) is distinct from c then raise exception 'Elige un paciente de la clínica'; end if;
  if p is null and length(btrim(coalesce(d->>'nombre', ''))) < 2 then raise exception 'Escribe el nombre del paciente'; end if;
  if app.dia(ini) < app.hoy() then raise exception 'Esa fecha ya pasó'; end if;
  if n is null or n not between 15 and 480 then raise exception 'Elige una duración'; end if;
  if i is null then insert into app.citas (clinica, sede, profesional, paciente, nombre, telefono, inicio, minutos, motivo, nota, rango)
      values (c, s, r, p, btrim(coalesce(d->>'nombre', '')), coalesce(d->>'telefono', ''), ini, n, left(coalesce(d->>'motivo', ''), 120), left(coalesce(d->>'nota', ''), 500), tstzrange(ini, ini + make_interval(mins => n))) returning id into i;
    if d ? 'espera' then update app.espera set activa = false where id = (d->>'espera')::uuid and clinica = c; end if;
    perform app.anotar('cita_creada', c, null, jsonb_build_object('cita', i));
  else perform 1 from app.citas x where x.id = i and x.clinica = c and app.puede(c, '{admin_clinica,admin_sede,recepcion,asistente,odontologo}', x.sede); if not found then raise exception 'No existe esa cita'; end if;
    update app.citas set sede = s, profesional = r, paciente = coalesce(p, paciente), inicio = ini, minutos = n, motivo = left(coalesce(d->>'motivo', motivo), 120), nota = left(coalesce(d->>'nota', nota), 500), rango = tstzrange(ini, ini + make_interval(mins => n)), estado = 'por_confirmar', recordada = null where id = i;
    perform app.anotar('cita_reprogramada', c, null, jsonb_build_object('cita', i)); end if;
  return i;
exception when exclusion_violation then raise exception 'Ese profesional ya tiene una cita a esa hora'; end $$;
create or replace function api.cita_cambiar(d jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare a app.citas; p uuid := (nullif(d->>'paciente', ''))::uuid; begin select * into a from app.citas where id = (d->>'id')::uuid for update; perform app.exigir(a.clinica, '{admin_clinica,admin_sede,recepcion,asistente,odontologo}', a.sede);
  if d ? 'estado' then update app.citas set estado = d->>'estado' where id = a.id; perform app.anotar('cita_estado', a.clinica, null, jsonb_build_object('cita', a.id, 'antes', a.estado, 'estado', d->>'estado')); end if;
  if d ? 'recordada' then update app.citas set recordada = now() where id = a.id; end if;
  if p is not null then if app.clinica_de(p) is distinct from a.clinica then raise exception 'Elige un paciente de la clínica'; end if; update app.citas set paciente = p where id = a.id; end if; end $$;
create or replace function api.espera_guardar(d jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare c uuid := (d->>'clinica')::uuid; s uuid := app.sede_en(c, (d->>'sede')::uuid); p uuid := (nullif(d->>'paciente', ''))::uuid; begin perform app.exigir(c, '{admin_clinica,admin_sede,recepcion,asistente,odontologo}', s);
  if d ? 'quitar' then update app.espera set activa = false where id = (d->>'quitar')::uuid and sede = s; return; end if;
  if p is not null and app.clinica_de(p) is distinct from c then raise exception 'Elige un paciente de la clínica'; end if;
  if p is null and length(btrim(coalesce(d->>'nombre', ''))) < 2 then raise exception 'Escribe el nombre del paciente'; end if;
  insert into app.espera (clinica, sede, paciente, nombre, telefono, motivo, minutos) values (c, s, p, btrim(coalesce(d->>'nombre', '')), coalesce(d->>'telefono', ''), left(coalesce(d->>'motivo', ''), 120), (d->>'minutos')::int); end $$;

-- ===== Reportes =====
create or replace function api.reportes(d jsonb) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare c uuid := (d->>'clinica')::uuid; s uuid := (nullif(d->>'sede', ''))::uuid; m date := date_trunc('month', (d->>'mes')::date)::date; ss uuid[]; begin
  perform app.exigir(c, '{admin_clinica,admin_sede}', s);
  select array_agg(id) into ss from app.sedes where clinica = c and (s is null or id = s) and app.puede(c, '{admin_clinica,admin_sede}', id);
  return jsonb_build_object(
    'meses', (select jsonb_agg(jsonb_build_object('mes', g::date, 'sedes', (select jsonb_agg(jsonb_build_object('id', e.id, 'nombre', e.nombre,
        'cobrado', (select coalesce(sum(monto), 0) from app.pagos p where p.sede = e.id and p.anulado is null and date_trunc('month', p.fecha at time zone 'America/Lima') = g),
        'atendidas', (select count(*) from app.citas a where a.sede = e.id and a.estado = 'atendida' and date_trunc('month', a.inicio at time zone 'America/Lima') = g)) order by e.nombre) from app.sedes e where e.id = any(ss))) order by g)
        from generate_series(m - interval '5 months', m, interval '1 month') g),
    'kpi', (select jsonb_agg(jsonb_build_object(
        'citas', (select count(*) from app.citas a where a.sede = any(ss) and a.estado in ('atendida','no_vino') and date_trunc('month', a.inicio at time zone 'America/Lima') = g),
        'no_vino', (select count(*) from app.citas a where a.sede = any(ss) and a.estado = 'no_vino' and date_trunc('month', a.inicio at time zone 'America/Lima') = g),
        'propuesto', (select coalesce(sum(app.neto(t)), 0) from app.tratamientos t join app.pacientes p on p.id = t.paciente where p.clinica = c and t.origen = 'plan' and t.estado <> 'anulado' and date_trunc('month', t.creado at time zone 'America/Lima') = g),
        'aceptado', (select coalesce(sum(app.neto(t)), 0) from app.tratamientos t join app.pacientes p on p.id = t.paciente where p.clinica = c and t.origen = 'plan' and t.estado <> 'anulado' and t.acepta and date_trunc('month', t.creado at time zone 'America/Lima') = g)) order by g)
        from generate_series(m - interval '1 month', m, interval '1 month') g),
    'medios', (select coalesce(jsonb_agg(x), '[]') from (select medio, sum(monto) total from app.pagos p where p.sede = any(ss) and p.anulado is null and date_trunc('month', p.fecha at time zone 'America/Lima') = m group by medio order by 2 desc) x),
    'anulados', (select count(*) from app.pagos p where p.sede = any(ss) and p.anulado is not null and date_trunc('month', p.anulado at time zone 'America/Lima') = m),
    'deudas', (select coalesce(jsonb_agg(x), '[]') from (select p.id, p.nombre, (app.cuenta(p.id)->>'hecho')::numeric - (app.cuenta(p.id)->>'pagado')::numeric monto from app.pacientes p where p.clinica = c and app.puede(c, '{admin_clinica,admin_sede}') and (app.cuenta(p.id)->>'hecho')::numeric > (app.cuenta(p.id)->>'pagado')::numeric order by 3 desc limit 100) x),
    'sin_cita', (select coalesce(jsonb_agg(x), '[]') from (select distinct p.id, p.nombre from app.pacientes p join app.tratamientos t on t.paciente = p.id and t.acepta and t.estado in ('pendiente','en_proceso') where p.clinica = c and not exists (select 1 from app.citas a where a.paciente = p.id and a.inicio > now() and a.estado <> 'cancelada') order by p.nombre limit 100) x),
    'sin_control', (select coalesce(jsonb_agg(x), '[]') from (select p.id, p.nombre from app.pacientes p join app.ortodoncias o on o.paciente = p.id and o.activa where p.clinica = c and coalesce((select max(k.fecha) from app.controles k where k.paciente = p.id), o.inicio::timestamptz) < now() - interval '42 days' order by p.nombre limit 100) x),
    'por_confirmar', (select count(*) from app.citas a where a.sede = any(ss) and a.estado = 'por_confirmar' and app.dia(a.inicio) = app.hoy() + 1)); end $$;

create or replace function api.auditoria(clinica uuid, antes bigint default null) returns jsonb language plpgsql stable security definer set search_path = '' as $$ begin
  if app.alcance(clinica) <> 'todo' then raise exception 'No tienes permiso para esto' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(to_jsonb(q) order by q.id desc), '[]') from (
    select a.id, a.fecha, a.accion, a.ip, x.nombre actor, coalesce(y.nombre, z.nombre) sobre from app.auditoria a
    left join app.perfiles x on x.id = a.actor left join app.perfiles y on y.id = a.sobre left join app.pacientes z on z.id = a.paciente
    where (a.clinica = auditoria.clinica or (a.clinica is null and exists (select 1 from app.miembros m where m.usuario = a.sobre and m.clinica = auditoria.clinica)))
      and (antes is null or a.id < antes) order by a.id desc limit 50) q); end $$;

create or replace function app.huella_tel(c uuid, t text) returns text language sql stable security definer set search_path = '' as $$
  select encode(sha256(convert_to((select sal from app.secretos where clinica = c) || right(regexp_replace(t, '\D', '', 'g'), 9), 'UTF8')), 'hex') $$;
create or replace function app.contacto_baja(i uuid, m text) returns void language plpgsql security definer set search_path = '' as $$ begin
  insert into app.contactos_bajas (contacto, clinica, autorizo_en, version, promo, huella, motivo, actor) select id, clinica, creado, autorizo, promo, app.huella_tel(clinica, telefono), m, app.yo() from app.contactos where id = i;
  delete from app.contactos where id = i; end $$;
create or replace function app.sello(a app.autorizaciones) returns text language sql stable security definer set search_path = '' as $$
  select encode(sha256(convert_to(concat_ws('|', a.id, a.paciente, extract(epoch from a.fecha), a.version, (select huella from app.textos_paciente where version = a.version), a.promo, a.firmante, a.documento, a.parentesco, a.sede, a.testigo, a.imagen), 'UTF8')), 'hex') $$;
create or replace function api.autorizacion_ver(d jsonb) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare i uuid := (d->>'paciente')::uuid; begin perform app.exigir(app.clinica_de(i), '{admin_clinica,admin_sede,recepcion,asistente,odontologo}');
  return jsonb_build_object('actual', (select to_jsonb(t) - 'registrada' from app.textos_paciente t order by version desc limit 1),
    'lista', (select coalesce(jsonb_agg(to_jsonb(a) - 'testigo' || jsonb_build_object('sede', s.nombre, 'intacta', a.huella = app.sello(a), 'texto', t.texto, 'casilla', t.casilla, 'promociones', t.promociones) order by a.fecha desc), '[]') from app.autorizaciones a join app.sedes s on s.id = a.sede join app.textos_paciente t on t.version = a.version where a.paciente = i)); end $$;
create or replace function api.autorizacion_firmar(d jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare i uuid := (d->>'paciente')::uuid; c uuid := app.clinica_de(i); u uuid := app.exigir(c, '{admin_clinica,admin_sede,recepcion,asistente,odontologo}'); p app.pacientes; a app.autorizaciones; begin
  select * into p from app.pacientes where id = i;
  if d->>'version' is distinct from (select max(version) from app.textos_paciente) then raise exception 'El texto cambió. Recarga la página y vuelve a firmar'; end if;
  if coalesce((d->>'acepta')::boolean, false) is not true then raise exception 'Falta marcar la autorización'; end if;
  if p.nacimiento > app.hoy() - interval '18 years' and coalesce(btrim(d->>'parentesco'), '') = '' then raise exception 'Es menor de edad: firma su madre, padre o tutor'; end if;
  a.id := gen_random_uuid(); a.paciente := i; a.fecha := date_trunc('milliseconds', now()); a.version := d->>'version'; a.promo := coalesce((d->>'promo')::boolean, false); a.firmante := btrim(coalesce(d->>'firmante', '')); a.documento := btrim(coalesce(d->>'documento', '')); a.parentesco := btrim(coalesce(d->>'parentesco', ''));
  if length(a.firmante) < 3 or length(a.documento) < 3 then raise exception 'Escribe el nombre y el documento de quien firma'; end if;
  a.imagen := d->>'imagen'; a.sede := app.sede_en(c, (d->>'sede')::uuid); a.testigo := u; a.testigo_nombre := (select nombre from app.perfiles where id = u); a.huella := app.sello(a);
  insert into app.autorizaciones select a.*; perform app.anotar_p('autorizacion_firmada', i, jsonb_build_object('autorizacion', a.id, 'version', a.version, 'promo', a.promo, 'sello', a.huella)); end $$;
create or replace function api.autorizacion_retirar(d jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare a app.autorizaciones; u uuid; begin select * into a from app.autorizaciones where id = (d->>'id')::uuid; u := app.exigir(app.clinica_de(a.paciente), '{admin_clinica,admin_sede,recepcion,asistente,odontologo}');
  if d->>'alcance' not in ('todo','promo') then raise exception 'Datos no válidos'; end if;
  update app.autorizaciones set retirada = now(), retiro_alcance = d->>'alcance', retiro_por = (select nombre from app.perfiles where id = u) where id = a.id;
  perform app.anotar_p('autorizacion_retirada', a.paciente, jsonb_build_object('autorizacion', a.id, 'alcance', d->>'alcance')); end $$;

-- ===== Marketing: cifras de todos los contactos y datos solo de quienes aceptaron promociones =====
create or replace function app.ve_mk(c uuid, s uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select case when s is null then exists (select 1 from app.miembros m where m.usuario = app.yo() and m.clinica = c and m.rol in ('admin_clinica','marketing') and m.sede is null) else app.puede(c, '{admin_clinica,marketing}', s) end $$;
create or replace function app.mk_lista(c uuid, de date, ha date, s text, ar text) returns table (fecha timestamptz, id uuid, nombre text, telefono text, correo text, area text, sede text) language sql stable security definer set search_path = '' as $$
  select * from (select distinct on (k.telefono) k.creado, k.id, k.nombre, k.telefono, k.correo, k.area, z.nombre from app.contactos k left join app.sedes z on z.id = k.sede
    where k.clinica = c and k.promo and k.promo_baja is null and app.dia(k.creado) between de and ha and app.ve_mk(c, k.sede) and (s = '' or k.sede::text = s) and (ar = '' or k.area = ar)
      and not exists (select 1 from app.contactos b where b.clinica = c and b.telefono = k.telefono and b.promo_baja > k.creado) order by k.telefono, k.creado desc) x order by 1 desc $$;
create or replace function api.marketing(d jsonb) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare c uuid := (d->>'clinica')::uuid; de date := (d->>'desde')::date; ha date := (d->>'hasta')::date; s text := coalesce(d->>'sede', ''); ar text := coalesce(d->>'area', ''); begin
  perform app.exigir(c, '{admin_clinica,marketing}');
  return (with p as (select x.* from app.contactos x where x.clinica = c and app.dia(x.creado) between de and ha and app.ve_mk(c, x.sede) and (s = '' or x.sede::text = s))
    select jsonb_build_object('todos', (select count(*) from p), 'agendados', (select count(*) from p where estado = 'agendado'), 'promo', (select count(*) from app.mk_lista(c, de, ha, s, '')),
      'areas', (select coalesce(jsonb_agg(jsonb_build_object('t', area, 'n', k, 'a', g) order by k desc, area), '[]') from (select area, count(*) k, count(*) filter (where estado = 'agendado') g from p group by 1) a),
      'sedes', (select coalesce(jsonb_agg(jsonb_build_object('t', coalesce(z.nombre, 'Sin sede'), 'n', a.k, 'a', a.g) order by a.k desc), '[]') from (select sede, count(*) k, count(*) filter (where estado = 'agendado') g from p group by 1) a left join app.sedes z on z.id = a.sede),
      'paginas', (select coalesce(jsonb_agg(jsonb_build_object('t', pagina, 'n', k, 'a', g) order by k desc, pagina), '[]') from (select pagina, count(*) k, count(*) filter (where estado = 'agendado') g from p group by 1) a),
      'semanas', (select jsonb_agg(jsonb_build_object('t', g::date, 'n', (select count(*) from p where app.dia(creado) between g::date and g::date + 6), 'a', (select count(*) from p where estado = 'agendado' and app.dia(creado) between g::date and g::date + 6)) order by g) from generate_series(greatest(date_trunc('week', de::timestamp), date_trunc('week', ha::timestamp) - interval '11 weeks'), ha::timestamp, interval '1 week') g),
      'total', (select count(*) from app.mk_lista(c, de, ha, s, ar)), 'lista', (select coalesce(jsonb_agg(x), '[]') from (select * from app.mk_lista(c, de, ha, s, ar) limit 100) x))); end $$;
create or replace function api.marketing_exportar(d jsonb) returns jsonb language plpgsql security definer set search_path = '' as $$
declare c uuid := (d->>'clinica')::uuid; r jsonb; begin perform app.exigir(c, '{admin_clinica,marketing}');
  select coalesce(jsonb_agg(jsonb_build_object('fecha', to_char(x.fecha at time zone 'America/Lima', 'YYYY-MM-DD'), 'nombre', x.nombre, 'telefono', x.telefono, 'correo', x.correo, 'area', x.area, 'sede', x.sede)), '[]') into r from app.mk_lista(c, (d->>'desde')::date, (d->>'hasta')::date, coalesce(d->>'sede', ''), coalesce(d->>'area', '')) x;
  perform app.anotar('marketing_exportado', c, null, jsonb_build_object('filas', jsonb_array_length(r))); return r; end $$;

-- Única función abierta a internet. Solo agrega: no lee, no cambia y no devuelve datos.
create or replace function api.contacto_nuevo(d jsonb) returns jsonb language plpgsql security definer set search_path = '' as $$
declare c uuid; n text; t text; m text; s uuid; ar text := coalesce(d->>'area', ''); x text; begin
  if jsonb_typeof(d) is distinct from 'object' or octet_length(d::text) > 6000 then raise exception 'Datos no válidos'; end if;
  -- Robots: llenan el campo oculto o envían al instante. Se les responde igual, sin guardar.
  if coalesce(d->>'trampa', '') <> '' or coalesce(d->>'seg', '') !~ '^[0-9]{1,7}$' or (d->>'seg')::int < 3 then return '{"ok": true}'; end if;
  select id into c from app.clinicas where web = d->>'web' and activa; if c is null then raise exception 'Datos no válidos'; end if;
  n := regexp_replace(btrim(regexp_replace(coalesce(d->>'nombre', ''), '[[:cntrl:]<>]', ' ', 'g')), '\s+', ' ', 'g'); t := regexp_replace(coalesce(d->>'telefono', ''), '\D', '', 'g'); m := lower(btrim(coalesce(d->>'correo', ''))); x := left(btrim(coalesce(d->>'caso', '')), 1000);
  if length(n) not between 2 and 120 then raise exception 'Escribe tu nombre'; end if;
  if t !~ '^[0-9]{8,15}$' or (t like '51%' and t !~ '^519[0-9]{8}$') then raise exception 'Revisa tu celular'; end if;
  if m <> '' and (length(m) > 160 or m !~ '^[^@[:space:]<>"]+@[^@[:space:]<>"]+\.[a-z]{2,}$') then raise exception 'Revisa tu correo'; end if;
  if not exists (select 1 from app.politicas where version = d->>'autorizo') then raise exception 'Falta tu autorización'; end if;
  if ar <> all (array['Ortodoncia','Ortopedia maxilar','Implantes y prótesis','Periodoncia','Endodoncia','Estética dental','Cirugía oral','Odontopediatría','Profilaxis','Dolor o molestias','Segunda opinión']) then ar := 'Otro'; end if;
  select id into s from app.sedes where clinica = c and activa and nombre = d->>'sede';
  perform pg_advisory_xact_lock(hashtext('contactos'));
  if (select count(*) from app.contactos where clinica = c and creado > now() - interval '1 day') >= 300 then raise exception 'Escríbenos por WhatsApp'; end if;
  if exists (select 1 from app.contactos where clinica = c and telefono = t and area = ar and creado > now() - interval '10 minutes') then return '{"ok": true}'; end if;
  -- Quien no llegó a ser paciente se borra a los 2 años, como dice la política de privacidad.
  perform app.contacto_baja(k.id, 'plazo') from app.contactos k where k.clinica = c and k.paciente is null and k.creado < now() - interval '2 years';
  delete from app.contactos_bajas where clinica = c and borrado < now() - interval '2 years';
  insert into app.contactos (clinica, nombre, telefono, correo, area, motivo, sede, dia, horario, caso, promo, autorizo, pagina) values (c, n, t, m, ar, left(coalesce(d->>'motivo', ''), 80), s,
    case when d->>'dia' = any ('{Lunes,Martes,Miércoles,Jueves,Viernes,Sábado}') then d->>'dia' else '' end, case when d->>'horario' = any ('{Mañana,Tarde}') then d->>'horario' else '' end, x, coalesce(d->>'promo', '') = 'true', d->>'autorizo', left(coalesce(d->>'pagina', ''), 40));
  return '{"ok": true}'; end $$;

create or replace function app.ve_contacto(c uuid, s uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select case when s is null then app.puede(c, '{admin_clinica,admin_sede,recepcion}') else app.puede(c, '{admin_clinica,admin_sede,recepcion}', s) end $$;
create or replace function api.contactos(d jsonb) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare c uuid := (d->>'clinica')::uuid; de date := coalesce(nullif(d->>'desde', '')::date, app.hoy() - 29); ha date := coalesce(nullif(d->>'hasta', '')::date, app.hoy()); s text := coalesce(d->>'sede', ''); es text := coalesce(d->>'estado', ''); ar text := coalesce(d->>'area', ''); n int := greatest(0, coalesce((d->>'salta')::int, 0)); begin
  perform app.exigir(c, '{admin_clinica,admin_sede,recepcion}');
  return jsonb_build_object('versiones', (select coalesce(jsonb_agg(version order by registrada desc), '[]') from app.politicas)) || (with p as (select x.* from app.contactos x where x.clinica = c and app.dia(x.creado) between de and ha and app.ve_contacto(c, x.sede) and (s = '' or (s = 'sin' and x.sede is null) or x.sede::text = s)),
      f as (select * from p where (es = '' or estado = es) and (ar = '' or area = ar))
    select jsonb_build_object('total', (select count(*) from f), 'resumen', jsonb_build_object('todos', (select count(*) from p),
        'estados', (select coalesce(jsonb_object_agg(estado, k), '{}') from (select estado, count(*) k from p group by 1) a),
        'areas', (select coalesce(jsonb_agg(jsonb_build_object('t', area, 'n', k, 'a', g) order by k desc, area), '[]') from (select area, count(*) k, count(*) filter (where estado = 'agendado') g from p group by 1) a),
        'sedes', (select coalesce(jsonb_agg(jsonb_build_object('t', coalesce(z.nombre, 'Sin sede'), 'n', a.k, 'a', a.g) order by a.k desc), '[]') from (select sede, count(*) k, count(*) filter (where estado = 'agendado') g from p group by 1) a left join app.sedes z on z.id = a.sede)),
      'lista', (select coalesce(jsonb_agg(x), '[]') from (select f.id, f.creado, f.nombre, f.telefono, f.correo, f.area, f.motivo, f.sede, z.nombre sede_n, f.dia, f.horario, f.caso, f.promo, f.promo_baja, f.autorizo, f.estado, f.nota, f.paciente, f.atendido, u.nombre atendio,
          (select count(*) from app.contactos o where o.clinica = c and o.telefono = f.telefono and o.creado < f.creado) antes,
          (select jsonb_build_object('id', q.id, 'nombre', q.nombre) from app.pacientes q where q.clinica = c and f.paciente is null and length(regexp_replace(q.telefono, '\D', '', 'g')) >= 9 and right(regexp_replace(q.telefono, '\D', '', 'g'), 9) = right(f.telefono, 9) order by q.creado limit 1) parecido
        from f left join app.sedes z on z.id = f.sede left join app.perfiles u on u.id = f.atendio order by f.creado desc, f.id limit 30 offset n) x))); end $$;
create or replace function api.contactos_nuevos(d jsonb) returns int language plpgsql stable security definer set search_path = '' as $$
declare c uuid := (d->>'clinica')::uuid; begin perform app.exigir(c, '{admin_clinica,admin_sede,recepcion}');
  return (select count(*) from app.contactos x where x.clinica = c and x.estado = 'nuevo' and app.ve_contacto(c, x.sede)); end $$;
create or replace function api.contacto_cambiar(d jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare k app.contactos; u uuid; p uuid := (nullif(d->>'paciente', ''))::uuid; begin
  select * into k from app.contactos where id = (d->>'id')::uuid; u := app.exigir(k.clinica, '{admin_clinica,admin_sede,recepcion}', k.sede);
  if p is not null and app.clinica_de(p) is distinct from k.clinica then raise exception 'No existe ese paciente'; end if;
  if d ? 'estado' and d->>'estado' not in ('nuevo','contactado','agendado','no_responde','descartado') then raise exception 'Datos no válidos'; end if;
  update app.contactos set estado = coalesce(d->>'estado', estado), nota = left(coalesce(d->>'nota', nota), 1000), paciente = coalesce(p, paciente), atendio = u, atendido = now() where id = k.id;
  perform app.anotar('contacto_atendido', k.clinica, null, jsonb_build_object('contacto', k.id) || (d - 'nota' - 'id')); end $$;
create or replace function api.contacto_borrar(d jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare k app.contactos; begin select * into k from app.contactos where id = (d->>'id')::uuid; perform app.exigir(k.clinica, '{admin_clinica}');
  if coalesce(d->>'motivo', '') not in ('pedido', 'error') then raise exception 'Indica por qué se borra'; end if;
  perform app.contacto_baja(k.id, d->>'motivo'); perform app.anotar('contacto_borrado', k.clinica, null, jsonb_build_object('contacto', k.id, 'motivo', d->>'motivo')); end $$;
create or replace function api.contacto_sin_promo(d jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare k app.contactos; begin select * into k from app.contactos where id = (d->>'id')::uuid; perform app.exigir(k.clinica, case when k.promo then '{admin_clinica,admin_sede,recepcion,marketing}'::text[] else '{admin_clinica,admin_sede,recepcion}' end, k.sede);
  update app.contactos set promo_baja = now() where clinica = k.clinica and telefono = k.telefono and promo and promo_baja is null;
  perform app.anotar('promociones_retiradas', k.clinica, null, jsonb_build_object('contacto', k.id)); end $$;
create or replace function api.politica(d jsonb) returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin perform app.exigir((d->>'clinica')::uuid, '{admin_clinica,admin_sede,recepcion}');
  return (select to_jsonb(p) from app.politicas p where version = d->>'version'); end $$;
-- Para responder a quien reclama: ¿este celular autorizó, y cuándo se borraron sus datos?
create or replace function api.contacto_constancia(d jsonb) returns jsonb language plpgsql security definer set search_path = '' as $$
declare c uuid := (d->>'clinica')::uuid; t text := regexp_replace(coalesce(d->>'telefono', ''), '\D', '', 'g'); r jsonb; begin perform app.exigir(c, '{admin_clinica}');
  if length(t) < 8 then raise exception 'Escribe el celular completo'; end if;
  select coalesce(jsonb_agg(x order by x.autorizo_en desc), '[]') into r from (
    select creado autorizo_en, autorizo as version, promo, promo_baja, null::text motivo, null::timestamptz borrado from app.contactos where clinica = c and right(telefono, 9) = right(t, 9)
    union all select autorizo_en, version, promo, null, motivo, borrado from app.contactos_bajas where clinica = c and huella = app.huella_tel(c, t)) x;
  perform app.anotar('constancia_consultada', c, null, jsonb_build_object('resultados', jsonb_array_length(r))); return r; end $$;
create or replace function api.contactos_exportar(d jsonb) returns jsonb language plpgsql security definer set search_path = '' as $$
declare c uuid := (d->>'clinica')::uuid; r jsonb; begin perform app.exigir(c, '{admin_clinica}');
  select coalesce(jsonb_agg(x), '[]') into r from (select to_char(f.creado at time zone 'America/Lima', 'YYYY-MM-DD HH24:MI') fecha, f.nombre, f.telefono, f.correo, f.area, f.motivo, z.nombre sede, f.dia, f.horario, f.caso, to_char(f.creado at time zone 'America/Lima', 'YYYY-MM-DD HH24:MI') autorizado, f.autorizo, f.promo and f.promo_baja is null promo, to_char(f.promo_baja at time zone 'America/Lima', 'YYYY-MM-DD HH24:MI') promo_baja, f.estado, f.nota, f.paciente is not null paciente
    from app.contactos f left join app.sedes z on z.id = f.sede where f.clinica = c and app.dia(f.creado) between (d->>'desde')::date and (d->>'hasta')::date order by f.creado desc limit 5000) x;
  perform app.anotar('contactos_exportados', c, null, jsonb_build_object('desde', d->>'desde', 'hasta', d->>'hasta', 'filas', jsonb_array_length(r))); return r; end $$;

revoke all on all functions in schema app, api from public, anon, authenticated;
grant execute on all functions in schema api to authenticated;
grant execute on function app.hook_clave(jsonb), app.hook_codigo(jsonb) to supabase_auth_admin;
grant usage on schema api to anon;
grant execute on function api.contacto_nuevo(jsonb) to anon;

-- Datos de arranque (solo la primera vez)
do $$ declare c uuid := (select id from app.clinicas order by creada limit 1); ss uuid[] := (select array_agg(id) from app.sedes where clinica = c); begin
  if not exists (select 1 from app.precios) then
-- PRECIOS>
    insert into app.precios (clinica, nombre, area, unidad, precio, orden) select c, x.* from (values ('Consulta y evaluación','General','Consulta',80,0),
      ('Radiografía periapical','General','Toma',40,1),
      ('Limpieza dental (profilaxis)','Profilaxis','Sesión',140,2),
      ('Curación temporal','General','Pieza',80,3),
      ('Resina simple','General','Pieza',120,4),
      ('Resina profunda o compleja','General','Pieza',170,5),
      ('Conducto, diente anterior','Endodoncia','Pieza',480,6),
      ('Conducto, premolar','Endodoncia','Pieza',600,7),
      ('Conducto, molar','Endodoncia','Pieza',800,8),
      ('Retratamiento de conducto','Endodoncia','Pieza',950,9),
      ('Extracción simple','Cirugía oral','Pieza',140,10),
      ('Muela del juicio erupcionada','Cirugía oral','Pieza',350,11),
      ('Muela del juicio con cirugía','Cirugía oral','Pieza',700,12),
      ('Destartraje','Periodoncia','Sesión',250,13),
      ('Gingivoplastia','Periodoncia','Pieza',300,14),
      ('Injerto de encía','Periodoncia','Pieza',600,15),
      ('Corona metal porcelana','Prótesis','Pieza',780,16),
      ('Corona libre de metal','Prótesis','Pieza',1500,17),
      ('Prótesis parcial removible','Prótesis','Prótesis',1500,18),
      ('Prótesis total','Prótesis','Arcada',1750,19),
      ('Implante con corona','Implantes','Pieza',3500,20),
      ('Blanqueamiento','Estética','Tratamiento',580,21),
      ('Carilla de porcelana','Estética','Pieza',1850,22),
      ('Brackets metálicos, inicial','Ortodoncia','Instalación',1000,23),
      ('Brackets metálicos, control','Ortodoncia','Mes',180,24),
      ('Brackets autoligables, inicial','Ortodoncia','Instalación',2000,25),
      ('Brackets autoligables, control','Ortodoncia','Mes',250,26),
      ('Brackets cerámicos, inicial','Ortodoncia','Instalación',1700,27),
      ('Invisalign, completo','Ortodoncia','Tratamiento',9000,28),
      ('Retenedores','Ortodoncia','Juego',400,29),
      ('Mantenedor de espacio','Ortopedia maxilar','Aparato',400,30),
      ('Aparato funcional','Ortopedia maxilar','Aparato',1000,31),
      ('Disyuntor (Hyrax o Haas)','Ortopedia maxilar','Aparato',2000,32),
      ('Sellante','Odontopediatría','Pieza',null,33),
      ('Flúor barniz','Odontopediatría','Aplicación',null,34),
      ('Tratamiento de nervio en diente de leche','Odontopediatría','Pieza',null,35)) x;
-- <PRECIOS
  end if;
  if not exists (select 1 from app.profesionales) then
    insert into app.profesionales (clinica, nombre, especialidad, sedes) values (c, 'Dra. Vanessa', 'Ortodoncia', ss), (c, 'Dr. Hans', 'Endodoncia', ss), (c, 'Dra. Joan', 'Cirugía oral', ss); end if; end $$;
notify pgrst, 'reload schema';
