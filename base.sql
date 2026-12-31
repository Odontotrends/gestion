-- Odontotrends Gestión: capa de autenticación, usuarios, roles y auditoría.
-- Se puede ejecutar varias veces sin perder datos.
create extension if not exists pgcrypto with schema public;
create schema if not exists app;
create schema if not exists api;
revoke all on schema app, api from public;
revoke create on schema public from public;
alter default privileges in schema app revoke execute on functions from public;
alter default privileges in schema api revoke execute on functions from public;
alter default privileges revoke execute on functions from public;

create table if not exists app.clinicas (
  id uuid primary key default gen_random_uuid(),
  nombre text not null, activa boolean not null default true, creada timestamptz not null default now());
create table if not exists app.sedes (
  id uuid primary key default gen_random_uuid(),
  clinica uuid not null references app.clinicas, nombre text not null, activa boolean not null default true,
  unique (clinica, nombre), unique (id, clinica));
create table if not exists app.perfiles (
  id uuid primary key references auth.users on delete restrict,
  nombre text not null check (length(btrim(nombre)) between 2 and 120),
  dueno boolean not null default false, activo boolean not null default true,
  debe_cambiar boolean not null default true, clave_vence timestamptz,
  fallos int not null default 0, bloqueado_hasta timestamptz, creado timestamptz not null default now());
create table if not exists app.miembros (
  usuario uuid not null references app.perfiles, clinica uuid not null references app.clinicas, sede uuid,
  rol text not null check (rol in ('admin_clinica','admin_sede','recepcion','asistente','odontologo','caja','marketing')),
  foreign key (sede, clinica) references app.sedes (id, clinica),
  check (rol <> 'admin_clinica' or sede is null), check (rol <> 'admin_sede' or sede is not null),
  unique nulls not distinct (usuario, clinica, sede, rol));
do $$ begin if not exists (select 1 from pg_constraint where conname = 'miembros_rol_check' and pg_get_constraintdef(oid) like '%marketing%') then
  alter table app.miembros drop constraint if exists miembros_rol_check; alter table app.miembros add constraint miembros_rol_check check (rol in ('admin_clinica','admin_sede','recepcion','asistente','odontologo','caja','marketing')); end if; end $$;
create index if not exists miembros_clinica on app.miembros (clinica);
create table if not exists app.auditoria (
  id bigint generated always as identity primary key, fecha timestamptz not null default now(),
  actor uuid, sobre uuid, clinica uuid, accion text not null, detalle jsonb not null default '{}', ip text);
create index if not exists auditoria_clinica on app.auditoria (clinica, id desc);

-- Nadie llega a las tablas directamente: solo por las funciones de "api".
alter table app.clinicas enable row level security;
alter table app.sedes enable row level security;
alter table app.perfiles enable row level security;
alter table app.miembros enable row level security;
alter table app.auditoria enable row level security;

-- La auditoría solo crece.
create or replace function app.no_tocar() returns trigger language plpgsql set search_path = '' as
$$ begin raise exception 'La auditoría no se modifica'; end $$;
drop trigger if exists auditoria_fija on app.auditoria;
create trigger auditoria_fija before update or delete on app.auditoria for each row execute function app.no_tocar();
drop trigger if exists auditoria_fija2 on app.auditoria;
create trigger auditoria_fija2 before truncate on app.auditoria for each statement execute function app.no_tocar();

create or replace function app.claims() returns jsonb language sql stable set search_path = '' as
$$ select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb $$;
create or replace function app.yo() returns uuid language sql stable set search_path = '' as
$$ select nullif(app.claims()->>'sub', '')::uuid $$;
create or replace function app.anotar(p_accion text, p_clinica uuid, p_sobre uuid, p_detalle jsonb default '{}') returns void
language sql security definer set search_path = '' as
$$ insert into app.auditoria (actor, sobre, clinica, accion, detalle, ip) values (app.yo(), p_sobre, p_clinica, p_accion, p_detalle,
   nullif(current_setting('request.headers', true), '')::jsonb->>'x-real-ip') $$;

-- Sesión completa: con doble factor, vigente, usuario activo y clave propia.
create or replace function app.exigir_sesion() returns uuid language plpgsql stable security definer set search_path = '' as $$
declare u uuid := app.yo(); begin
  if u is null or app.claims()->>'aal' is distinct from 'aal2'
     or not exists (select 1 from auth.sessions s where s.id = (app.claims()->>'session_id')::uuid and s.user_id = u)
     or not exists (select 1 from app.perfiles p where p.id = u and p.activo and not p.debe_cambiar) then
    raise exception 'Sesión no válida' using errcode = '42501';
  end if;
  return u; end $$;

-- Alcance para administrar usuarios: 'todo' (clínica entera), 'sede' (solo las suyas) o error.
create or replace function app.alcance(p_clinica uuid) returns text language plpgsql stable security definer set search_path = '' as $$
declare u uuid := app.exigir_sesion(); begin
  if exists (select 1 from app.perfiles where id = u and dueno)
     or exists (select 1 from app.miembros where usuario = u and clinica = p_clinica and rol = 'admin_clinica') then return 'todo'; end if;
  if exists (select 1 from app.miembros where usuario = u and clinica = p_clinica and rol = 'admin_sede') then return 'sede'; end if;
  raise exception 'No tienes permiso para esto' using errcode = '42501'; end $$;

create or replace function app.mis_sedes(p_clinica uuid) returns setof uuid language sql stable security definer set search_path = '' as
$$ select sede from app.miembros where usuario = app.yo() and clinica = p_clinica and rol = 'admin_sede' $$;

-- ¿Puedo administrar a esta persona?
create or replace function app.exigir_sobre(p_clinica uuid, p_usuario uuid) returns void language plpgsql stable security definer set search_path = '' as $$
declare a text := app.alcance(p_clinica); soy_dueno boolean; begin
  select dueno into soy_dueno from app.perfiles where id = app.yo();
  if not exists (select 1 from app.miembros where usuario = p_usuario and clinica = p_clinica) then
    raise exception 'Esa persona no pertenece a la clínica' using errcode = '42501'; end if;
  if soy_dueno then return; end if;
  if (select dueno from app.perfiles where id = p_usuario)
     or exists (select 1 from app.miembros where usuario = p_usuario and clinica <> p_clinica)
     or (a = 'sede' and exists (select 1 from app.miembros m where m.usuario = p_usuario
         and (m.rol in ('admin_clinica','admin_sede') or m.sede is null or m.sede not in (select app.mis_sedes(p_clinica))))) then
    raise exception 'No tienes permiso sobre esa persona' using errcode = '42501'; end if; end $$;

create or replace function app.clave_temporal() returns text language plpgsql volatile set search_path = '' as $$
declare a text := 'abcdefghjkmnpqrstuvwxyz23456789'; r text := ''; b bytea; i int; n int := 0; begin
  while n < 16 loop
    b := public.gen_random_bytes(32);
    for i in 0..31 loop
      if n < 16 and get_byte(b, i) < 248 then
        r := r || case when n > 0 and n % 4 = 0 then '-' else '' end || substr(a, get_byte(b, i) % 31 + 1, 1); n := n + 1; end if;
    end loop; end loop;
  return r; end $$;

create or replace function app.poner_roles(p_clinica uuid, p_usuario uuid, p_roles jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare a text; begin
  if jsonb_typeof(p_roles) is distinct from 'array' or jsonb_array_length(p_roles) = 0 then raise exception 'Elige al menos un rol'; end if;
  if app.yo() is not null then
    a := app.alcance(p_clinica);
    if a = 'sede' and exists (select 1 from jsonb_to_recordset(p_roles) as x(rol text, sede uuid)
        where x.rol in ('admin_clinica','admin_sede') or x.sede is null or x.sede not in (select app.mis_sedes(p_clinica))) then
      raise exception 'Solo puedes dar roles de tu sede' using errcode = '42501'; end if;
  end if;
  delete from app.miembros where usuario = p_usuario and clinica = p_clinica;
  insert into app.miembros (usuario, clinica, sede, rol)
    select distinct p_usuario, p_clinica, x.sede, x.rol from jsonb_to_recordset(p_roles) as x(rol text, sede uuid);
end $$;

create or replace function app.exigir_admin(p_clinica uuid) returns void language plpgsql stable security definer set search_path = '' as $$ begin
  if not exists (select 1 from app.miembros m join app.perfiles p on p.id = m.usuario
      where m.clinica = p_clinica and m.rol = 'admin_clinica' and p.activo) then
    raise exception 'La clínica debe tener al menos un administrador activo'; end if; end $$;

create or replace function app.nuevo_usuario(p_correo text, p_nombre text, p_clave text, p_dueno boolean default false) returns uuid
language plpgsql security definer set search_path = '' as $$
declare u uuid := gen_random_uuid(); c text := lower(btrim(p_correo)); begin
  if c !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'El correo no es válido'; end if;
  if exists (select 1 from auth.users where lower(email) = c) then raise exception 'Ese correo ya está registrado'; end if;
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
      created_at, updated_at, confirmation_token, recovery_token, email_change, email_change_token_new)
    values ('00000000-0000-0000-0000-000000000000', u, 'authenticated', 'authenticated', c, public.crypt(p_clave, public.gen_salt('bf', 10)), now(),
      '{"provider":"email","providers":["email"]}', '{}', now(), now(), '', '', '', '');
  insert into auth.identities (provider_id, user_id, identity_data, provider, created_at, updated_at)
    values (u::text, u, jsonb_build_object('sub', u::text, 'email', c, 'email_verified', true), 'email', now(), now());
  insert into app.perfiles (id, nombre, dueno, clave_vence) values (u, btrim(p_nombre), p_dueno, now() + interval '72 hours');
  return u; end $$;

-- Al cambiar la clave desde el sistema, deja de ser temporal.
create or replace function app.clave_cambiada() returns trigger language plpgsql security definer set search_path = '' as $$ begin
  if new.encrypted_password is distinct from old.encrypted_password and coalesce(current_setting('app.interno', true), '') <> 'si' then
    update app.perfiles set debe_cambiar = false, clave_vence = null where id = new.id;
    insert into app.auditoria (actor, sobre, accion) values (new.id, new.id, 'clave_cambiada'); end if;
  return new; end $$;
drop trigger if exists app_clave on auth.users;
create trigger app_clave after update of encrypted_password on auth.users for each row execute function app.clave_cambiada();

-- Ingreso completo (contraseña y código).
create or replace function app.ingreso() returns trigger language plpgsql security definer set search_path = '' as $$ begin
  if new.aal::text = 'aal2' and old.aal::text is distinct from 'aal2' then
    insert into app.auditoria (actor, sobre, accion, ip) values (new.user_id, new.user_id, 'ingreso', host(new.ip)); end if;
  return new; end $$;
drop trigger if exists app_ingreso on auth.sessions;
create trigger app_ingreso after update of aal on auth.sessions for each row execute function app.ingreso();

-- Bloqueo: 5 fallos seguidos de contraseña o de código bloquean 15 minutos.
create or replace function app.intento(p jsonb, p_tipo text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare u uuid := (p->>'user_id')::uuid; f app.perfiles; begin
  select * into f from app.perfiles where id = u for update;
  if not found or not f.activo or f.bloqueado_hasta > now() or (f.debe_cambiar and f.clave_vence < now()) then
    return '{"decision":"reject","message":"Invalid login credentials"}'; end if;
  if (p->>'valid')::boolean then
    if p_tipo = 'codigo' then update app.perfiles set fallos = 0, bloqueado_hasta = null where id = u; end if;
    return '{"decision":"continue"}'; end if;
  update app.perfiles set fallos = case when f.fallos + 1 >= 5 then 0 else f.fallos + 1 end,
    bloqueado_hasta = case when f.fallos + 1 >= 5 then now() + interval '15 minutes' end where id = u;
  insert into app.auditoria (actor, sobre, accion) values (u, u, case when f.fallos + 1 >= 5 then 'cuenta_bloqueada' else 'fallo_' || p_tipo end);
  return '{"decision":"continue"}'; end $$;
create or replace function app.hook_clave(event jsonb) returns jsonb language sql security definer set search_path = '' as $$ select app.intento(event, 'clave') $$;
create or replace function app.hook_codigo(event jsonb) returns jsonb language sql security definer set search_path = '' as $$ select app.intento(event, 'codigo') $$;

-- ===== Lo que puede llamar la página =====
create or replace function api.yo() returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare u uuid := app.yo(); p app.perfiles; begin
  select * into p from app.perfiles where id = u and activo;
  if not found or not exists (select 1 from auth.sessions s where s.id = (app.claims()->>'session_id')::uuid and s.user_id = u) then
    raise exception 'Sesión no válida' using errcode = '42501'; end if;
  if p.debe_cambiar or app.claims()->>'aal' is distinct from 'aal2' then
    return jsonb_build_object('nombre', p.nombre, 'debe_cambiar', p.debe_cambiar, 'completa', false); end if;
  perform app.exigir_sesion();
  return jsonb_build_object('id', u, 'nombre', p.nombre, 'dueno', p.dueno, 'debe_cambiar', false, 'completa', true, 'clinicas', coalesce((
    select jsonb_agg(jsonb_build_object('id', c.id, 'nombre', c.nombre,
      'sedes', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'nombre', s.nombre) order by s.nombre), '[]') from app.sedes s where s.clinica = c.id and s.activa),
      'roles', (select coalesce(jsonb_agg(jsonb_build_object('rol', m.rol, 'sede', m.sede)), '[]') from app.miembros m where m.clinica = c.id and m.usuario = u)) order by c.nombre)
    from app.clinicas c where c.activa and (p.dueno or exists (select 1 from app.miembros m where m.clinica = c.id and m.usuario = u))), '[]')); end $$;

create or replace function api.usuarios(clinica uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare a text := app.alcance(clinica); begin
  return (select coalesce(jsonb_agg(x order by x->>'nombre'), '[]') from (
    select jsonb_build_object('id', p.id, 'nombre', p.nombre, 'correo', u.email, 'activo', p.activo, 'dueno', p.dueno, 'temporal', p.debe_cambiar,
      'vencida', p.debe_cambiar and p.clave_vence < now(), 'bloqueado', coalesce(p.bloqueado_hasta > now(), false),
      'doble', exists (select 1 from auth.mfa_factors f where f.user_id = p.id and f.status::text = 'verified'),
      'ultimo', (select max(z.fecha) from app.auditoria z where z.actor = p.id and z.accion = 'ingreso'),
      'roles', (select jsonb_agg(jsonb_build_object('rol', m.rol, 'sede', m.sede)) from app.miembros m where m.usuario = p.id and m.clinica = usuarios.clinica)) x
    from app.perfiles p join auth.users u on u.id = p.id
    where exists (select 1 from app.miembros m where m.usuario = p.id and m.clinica = usuarios.clinica
      and (a = 'todo' or m.sede in (select app.mis_sedes(usuarios.clinica))))) q); end $$;

create or replace function api.crear_usuario(clinica uuid, correo text, nombre text, roles jsonb) returns jsonb language plpgsql security definer set search_path = '' as $$
declare k text := app.clave_temporal(); u uuid; begin
  perform app.alcance(clinica);
  u := app.nuevo_usuario(correo, nombre, k);
  perform app.poner_roles(clinica, u, roles);
  perform app.anotar('usuario_creado', clinica, u, jsonb_build_object('roles', roles));
  return jsonb_build_object('id', u, 'clave', k); end $$;

create or replace function api.editar_usuario(clinica uuid, usuario uuid, nombre text, roles jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare antes jsonb; begin
  perform app.exigir_sobre(clinica, usuario);
  select jsonb_agg(jsonb_build_object('rol', m.rol, 'sede', m.sede)) into antes from app.miembros m where m.usuario = editar_usuario.usuario and m.clinica = editar_usuario.clinica;
  update app.perfiles p set nombre = btrim(editar_usuario.nombre) where p.id = usuario;
  perform app.poner_roles(clinica, usuario, roles);
  perform app.exigir_admin(clinica);
  perform app.anotar('usuario_editado', clinica, usuario, jsonb_build_object('antes', antes, 'roles', roles)); end $$;

create or replace function api.activar_usuario(clinica uuid, usuario uuid, activo boolean) returns void language plpgsql security definer set search_path = '' as $$ begin
  perform app.exigir_sobre(clinica, usuario);
  if usuario = app.yo() then raise exception 'No puedes desactivar tu propia cuenta'; end if;
  update app.perfiles p set activo = activar_usuario.activo where p.id = usuario;
  if not activo then delete from auth.sessions where user_id = usuario; end if;
  perform app.exigir_admin(clinica);
  perform app.anotar(case when activo then 'usuario_activado' else 'usuario_desactivado' end, clinica, usuario); end $$;

-- Clave temporal nueva; si perdió el celular, también borra su doble factor.
create or replace function api.restablecer(clinica uuid, usuario uuid, quitar_doble boolean) returns jsonb language plpgsql security definer set search_path = '' as $$
declare k text := app.clave_temporal(); begin
  perform app.exigir_sobre(clinica, usuario);
  if usuario = app.yo() then raise exception 'Tu propia contraseña se cambia en Mi cuenta'; end if;
  perform set_config('app.interno', 'si', true);
  update auth.users set encrypted_password = public.crypt(k, public.gen_salt('bf', 10)), updated_at = now() where id = usuario;
  perform set_config('app.interno', '', true);
  update app.perfiles set debe_cambiar = true, clave_vence = now() + interval '72 hours', fallos = 0, bloqueado_hasta = null where id = usuario;
  if quitar_doble then delete from auth.mfa_factors where user_id = usuario; end if;
  delete from auth.sessions where user_id = usuario;
  perform app.anotar('acceso_restablecido', clinica, usuario, jsonb_build_object('doble_factor_borrado', quitar_doble));
  return jsonb_build_object('clave', k); end $$;

create or replace function api.auditoria(clinica uuid, antes bigint default null) returns jsonb language plpgsql stable security definer set search_path = '' as $$ begin
  if app.alcance(clinica) <> 'todo' then raise exception 'No tienes permiso para esto' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(to_jsonb(q) order by q.id desc), '[]') from (
    select a.id, a.fecha, a.accion, a.ip, x.nombre actor, y.nombre sobre from app.auditoria a
    left join app.perfiles x on x.id = a.actor left join app.perfiles y on y.id = a.sobre
    where (a.clinica = auditoria.clinica or (a.clinica is null and exists (select 1 from app.miembros m where m.usuario = a.sobre and m.clinica = auditoria.clinica)))
      and (antes is null or a.id < antes) order by a.id desc limit 50) q); end $$;

-- Permisos mínimos
revoke all on all functions in schema app, api from public, anon, authenticated;
grant usage on schema api to authenticated;
grant execute on all functions in schema api to authenticated;
grant usage on schema app to supabase_auth_admin;
grant execute on function app.hook_clave(jsonb), app.hook_codigo(jsonb) to supabase_auth_admin;

do $$ declare c uuid; begin
  if not exists (select 1 from app.clinicas) then
    insert into app.clinicas (nombre) values ('Odontotrends') returning id into c;
    insert into app.sedes (clinica, nombre) values (c, 'Los Olivos'), (c, 'Lince'); end if; end $$;
notify pgrst, 'reload schema';
