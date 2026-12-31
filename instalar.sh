#!/bin/bash
# Instala o actualiza Odontotrends Gestión. Se puede ejecutar varias veces.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
DOM=${DOM:-gestion.odontotrends.com}
REPO=${REPO:-https://raw.githubusercontent.com/odontotrends/gestion/main}
AV=2.200.0; PV=16.8
D=/opt/gestion; C=/etc/gestion
paso() { echo; echo "== $*"; }
trap 'echo; echo "ALGO FALLO en la linea $LINENO. Manda una foto de esta pantalla."' ERR
[ "$(id -u)" = 0 ] || { echo "Hay que ejecutarlo como root"; exit 1; }
[ -f /etc/letsencrypt/live/$DOM/fullchain.pem ] || { echo "Falta el certificado de $DOM"; exit 1; }
case $(uname -m) in
  aarch64) AA=arm64; PA=aarch64; AS=8f0445af13377c0c9e691dd74fa9488316edf66767f2937427c962763f894a18; PS=1503b44f19e306e1419360db2c3ad2cf114f4b5bab64b269b87ed1e9b7ee3d38;;
  x86_64) AA=x86; PA=x86-64; AS=84447339cac18d6932a2fb849e021056c9e0a8a74a65c433cde9af16851dafe1; PS=b71a3d14938c9539d04080d14ecfb21bf2ee010feb8f20261abd38eabcaf2fac;;
  *) echo "Procesador no soportado"; exit 1;;
esac

paso "1 de 6: programas"
apt-get update -qq
apt-get install -y -qq postgresql nginx curl xz-utils openssl >/dev/null
systemctl enable --now postgresql nginx >/dev/null 2>&1
T=$(mktemp -d); chmod 755 $T
bajar() { curl -fsSL --retry 3 -o "$2" "$1"; }
for f in index.html app.js base.sql modulos.sql instalar.sh; do bajar "$REPO/$f?$(date +%s)" $T/$f; done
grep -q 'id="raiz"' $T/index.html || { echo "En GitHub falta subir el index.html nuevo"; exit 1; }
mkdir -p $D $C; chmod 700 $C

paso "2 de 6: servicio de acceso y API"
if [ "$(cat $D/version 2>/dev/null)" != "$AV $PV" ]; then
  bajar https://github.com/supabase/auth/releases/download/v$AV/auth-v$AV-$AA.tar.gz $T/a.tgz
  bajar https://github.com/PostgREST/postgrest/releases/download/v$PV/postgrest-v$PV-linux-static-$PA.tar.xz $T/p.txz
  echo "$AS  $T/a.tgz" | sha256sum -c --quiet
  echo "$PS  $T/p.txz" | sha256sum -c --quiet
  rm -rf $D/auth.n; mkdir -p $D/auth.n $D/api
  tar xzf $T/a.tgz --no-same-owner -C $D/auth.n
  tar xJf $T/p.txz --no-same-owner -C $T; install -m 755 $T/postgrest $D/api/postgrest.n; mv $D/api/postgrest.n $D/api/postgrest
  chmod -R a+rX $D/auth.n
  systemctl stop gestion-auth 2>/dev/null || true
  rm -rf $D/auth; mv $D/auth.n $D/auth
  echo "$AV $PV" > $D/version
fi
for u in gestion-auth gestion-api; do id $u >/dev/null 2>&1 || useradd --system --no-create-home --shell /usr/sbin/nologin $u; done

paso "3 de 6: base de datos"
umask 077
if [ ! -f $C/claves ]; then
  printf 'JWT=%s\nDBA=%s\nDBP=%s\n' "$(openssl rand -hex 32)" "$(openssl rand -hex 24)" "$(openssl rand -hex 24)" > $C/claves.n
  mv $C/claves.n $C/claves
fi
. $C/claves
sql() { (cd /; runuser -u postgres -- psql -qAtX -v ON_ERROR_STOP=1 "$@"); }
[ "$(sql -c "select 1 from pg_database where datname='gestion'")" = 1 ] || sql -c "create database gestion"
sql -d gestion >/dev/null <<S
set log_statement='none'; set log_min_error_statement='panic'; set client_min_messages='warning';
do \$\$ begin
 if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin noinherit; end if;
 if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin noinherit; end if;
 if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role nologin noinherit; end if;
 if not exists (select 1 from pg_roles where rolname='supabase_auth_admin') then create role supabase_auth_admin login noinherit; end if;
 if not exists (select 1 from pg_roles where rolname='authenticator') then create role authenticator login noinherit; end if;
end \$\$;
alter role supabase_auth_admin password '$DBA'; alter role authenticator password '$DBP';
alter role supabase_auth_admin set search_path='auth';
grant anon, authenticated to authenticator;
revoke connect on database gestion from public;
grant connect on database gestion to supabase_auth_admin, authenticator;
create schema if not exists auth authorization supabase_auth_admin;
S
cat > $C/auth.env <<S
GOTRUE_API_HOST=127.0.0.1
GOTRUE_API_PORT=9999
API_EXTERNAL_URL=https://$DOM/auth/v1
GOTRUE_SITE_URL=https://$DOM
GOTRUE_DB_DRIVER=postgres
GOTRUE_DB_DATABASE_URL=postgres://supabase_auth_admin:$DBA@127.0.0.1:5432/gestion?sslmode=disable
GOTRUE_DB_MAX_POOL_SIZE=10
GOTRUE_JWT_SECRET=$JWT
GOTRUE_JWT_EXP=600
GOTRUE_JWT_AUD=authenticated
GOTRUE_JWT_DEFAULT_GROUP_NAME=authenticated
GOTRUE_JWT_ADMIN_ROLES=service_role
GOTRUE_DISABLE_SIGNUP=true
GOTRUE_EXTERNAL_EMAIL_ENABLED=true
GOTRUE_EXTERNAL_PHONE_ENABLED=false
GOTRUE_EXTERNAL_ANONYMOUS_USERS_ENABLED=false
GOTRUE_MAILER_AUTOCONFIRM=false
GOTRUE_PASSWORD_MIN_LENGTH=12
GOTRUE_MFA_TOTP_ENROLL_ENABLED=true
GOTRUE_MFA_TOTP_VERIFY_ENABLED=true
GOTRUE_MFA_MAX_ENROLLED_FACTORS=5
GOTRUE_SESSIONS_TIMEBOX=12h
GOTRUE_SESSIONS_INACTIVITY_TIMEOUT=1h
GOTRUE_SECURITY_UPDATE_PASSWORD_REQUIRE_CURRENT_PASSWORD=true
GOTRUE_SECURITY_REFRESH_TOKEN_ROTATION_ENABLED=true
GOTRUE_SECURITY_REFRESH_TOKEN_REUSE_INTERVAL=10
GOTRUE_RATE_LIMIT_HEADER=X-Real-IP
GOTRUE_HOOK_PASSWORD_VERIFICATION_ATTEMPT_ENABLED=true
GOTRUE_HOOK_PASSWORD_VERIFICATION_ATTEMPT_URI=pg-functions://postgres/app/hook_clave
GOTRUE_HOOK_MFA_VERIFICATION_ATTEMPT_ENABLED=true
GOTRUE_HOOK_MFA_VERIFICATION_ATTEMPT_URI=pg-functions://postgres/app/hook_codigo
GOTRUE_LOG_LEVEL=warn
S
cat > $C/api.env <<S
PGRST_DB_URI=postgres://authenticator:$DBP@127.0.0.1:5432/gestion
PGRST_DB_SCHEMAS=api
PGRST_DB_ANON_ROLE=anon
PGRST_DB_POOL=10
PGRST_JWT_SECRET=$JWT
PGRST_JWT_AUD=authenticated
PGRST_SERVER_HOST=127.0.0.1
PGRST_SERVER_PORT=3000
PGRST_OPENAPI_MODE=disabled
PGRST_LOG_LEVEL=error
S
umask 022
(set -a; . $C/auth.env; set +a; cd $D/auth; ./auth migrate) > $T/mig.log 2>&1 || { tail -5 $T/mig.log; false; }
sql -d gestion -c "set client_min_messages='warning'" -1 -f - < $T/base.sql >/dev/null
sql -d gestion -c "set client_min_messages='warning'" -1 -f - < $T/modulos.sql >/dev/null

paso "4 de 6: servicios"
unidad() { cat > /etc/systemd/system/$1.service <<S
[Unit]
Description=$2
After=network.target postgresql.service
Wants=postgresql.service
[Service]
User=$1
EnvironmentFile=$C/$3
WorkingDirectory=$4
ExecStart=$5
Restart=always
RestartSec=3
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
PrivateDevices=yes
MemoryMax=512M
[Install]
WantedBy=multi-user.target
S
}
unidad gestion-auth "Gestion: acceso" auth.env $D/auth "$D/auth/auth serve"
unidad gestion-api "Gestion: API" api.env $D/api $D/api/postgrest
cat > /etc/systemd/system/gestion-respaldo.service <<S
[Unit]
Description=Gestion: respaldo diario de la base
[Service]
Type=oneshot
UMask=0077
ExecStart=/bin/bash -c 'set -eo pipefail; d=/var/backups/gestion; mkdir -p \$d; cd /; runuser -u postgres -- pg_dump -Fc gestion > \$d/tmp; mv \$d/tmp \$d/gestion-\$(date +%%F).dump; find \$d -name "*.dump" -mtime +14 -delete'
S
cat > /etc/systemd/system/gestion-respaldo.timer <<S
[Unit]
Description=Gestion: respaldo diario
[Timer]
OnCalendar=*-*-* 07:30:00 UTC
Persistent=true
[Install]
WantedBy=timers.target
S
systemctl daemon-reload
systemctl enable gestion-auth gestion-api >/dev/null 2>&1
systemctl restart gestion-auth gestion-api
systemctl enable --now gestion-respaldo.timer >/dev/null 2>&1

paso "5 de 6: pagina"
mkdir -p $D/web; install -m 644 $T/index.html $T/app.js $D/web/
S6='#'; if [ -f /proc/net/if_inet6 ]; then S6=''; fi
V=$(sha256sum $D/web/app.js | cut -c1-12); sed -i "s/app\.js?v=[a-z0-9]*/app.js?v=$V/" $D/web/index.html
cat > /etc/nginx/sites-available/gestion <<S
limit_req_zone \$binary_remote_addr zone=acceso:10m rate=240r/m;
limit_req_zone \$binary_remote_addr zone=api:10m rate=20r/s;
limit_req_zone \$binary_remote_addr zone=contacto:10m rate=6r/m;
map \$http_origin \$web_ok { default ""; "https://odontotrends.com" \$http_origin; "https://www.odontotrends.com" \$http_origin; }
server {
  listen 80;
  ${S6}listen [::]:80;
  server_name $DOM;
  location / { return 301 https://$DOM\$request_uri; }
}
server {
  listen 80 default_server; 
  ${S6}listen [::]:80 default_server;
  server_name _; return 444;
}
server {
  listen 443 ssl;
  ${S6}listen [::]:443 ssl;
  server_name $DOM;
  ssl_certificate /etc/letsencrypt/live/$DOM/fullchain.pem;
  ssl_certificate_key /etc/letsencrypt/live/$DOM/privkey.pem;
  ssl_protocols TLSv1.2 TLSv1.3; ssl_session_cache shared:G:5m; ssl_session_tickets off;
  server_tokens off; client_max_body_size 256k; root $D/web;
  add_header Strict-Transport-Security "max-age=31536000" always;
  add_header X-Content-Type-Options nosniff always;
  add_header Referrer-Policy no-referrer always;
  add_header X-Robots-Tag "noindex, nofollow" always;
  add_header Cache-Control no-store always;
  add_header Permissions-Policy "camera=(), microphone=(), geolocation=()" always;
  add_header Content-Security-Policy "default-src 'none'; script-src 'self'; style-src 'unsafe-inline' https://fonts.googleapis.com; font-src https://fonts.gstatic.com; img-src 'self' data:; connect-src 'self'; form-action 'none'; base-uri 'none'; frame-ancestors 'none'" always;
  proxy_set_header Host \$host;
  proxy_set_header X-Real-IP \$remote_addr;
  proxy_set_header X-Forwarded-For \$remote_addr;
  proxy_set_header X-Forwarded-Proto https;
  location / { try_files \$uri /index.html; }
  location ~ ^/auth/v1/(token|user|logout|factors(/[0-9a-f-]+(/(challenge|verify))?)?)\$ {
    limit_req zone=acceso burst=60 nodelay; limit_req_status 429;
    rewrite ^/auth/v1(/.*)\$ \$1 break; proxy_pass http://127.0.0.1:9999;
  }
  location = /rest/v1/rpc/imagen_subir {
    client_max_body_size 5m; limit_req zone=api burst=10 nodelay; limit_req_status 429;
    rewrite ^/rest/v1(/.*)\$ \$1 break; proxy_pass http://127.0.0.1:3000;
  }
  # Formulario de la pagina web: solo agrega contactos, siempre sin sesion.
  location = /rest/v1/rpc/contacto_nuevo {
    if (\$web_ok = "") { return 403; }
    if (\$request_method != POST) { return 405; }
    client_max_body_size 8k; limit_req zone=contacto burst=5 nodelay; limit_req_status 429;
    proxy_set_header Host \$host; proxy_set_header X-Real-IP \$remote_addr; proxy_set_header X-Forwarded-For \$remote_addr; proxy_set_header X-Forwarded-Proto https;
    proxy_set_header Content-Type application/json; proxy_set_header Accept application/json; proxy_set_header Authorization ""; proxy_set_header Prefer ""; proxy_set_header Origin ""; proxy_set_header Cookie "";
    proxy_set_header Accept-Profile ""; proxy_set_header Content-Profile "";
    add_header Access-Control-Allow-Origin \$web_ok always; add_header Vary Origin always; add_header Cache-Control no-store always; add_header X-Content-Type-Options nosniff always; add_header Strict-Transport-Security "max-age=31536000" always;
    rewrite ^/rest/v1(/.*)\$ \$1 break; proxy_pass http://127.0.0.1:3000;
  }
  location ~ ^/rest/v1/rpc/[a-z_]+\$ {
    limit_req zone=api burst=40 nodelay; limit_req_status 429;
    rewrite ^/rest/v1(/.*)\$ \$1 break; proxy_pass http://127.0.0.1:3000;
  }
  location /auth/ { return 404; }
  location /rest/ { return 404; }
}
S
rm -f /etc/nginx/sites-enabled/default
ln -sf ../sites-available/gestion /etc/nginx/sites-enabled/gestion
nginx -t >/dev/null 2>$T/ng.log || { cat $T/ng.log; false; }
systemctl reload nginx
mkdir -p /etc/letsencrypt/renewal-hooks/deploy
printf '#!/bin/sh\nsystemctl reload nginx\n' > /etc/letsencrypt/renewal-hooks/deploy/nginx; chmod 755 /etc/letsencrypt/renewal-hooks/deploy/nginx
cat > /usr/local/bin/actualizar <<S
#!/bin/bash
set -e
t=\$(mktemp); curl -fsSL -o \$t "$REPO/instalar.sh?\$(date +%s)"; DOM=$DOM REPO=$REPO bash \$t
S
chmod 755 /usr/local/bin/actualizar

cat > /usr/local/bin/borrar-pruebas <<'S'
#!/bin/bash
# Borra pacientes, citas y pagos de prueba. Conserva usuarios, precios, profesionales y la actividad.
set -euo pipefail
sql() { (cd /; runuser -u postgres -- psql -qAtX -v ON_ERROR_STOP=1 -d gestion "$@"); }
n=$(sql -c "select count(*) from app.pacientes")
if [ "$n" -gt 30 ]; then echo "Hay $n pacientes: parece la base real. No se borra nada."; exit 1; fi
echo "Se borraran $n pacientes de prueba con sus citas, historias y pagos."
read -rp "Escribe borrar y Enter para continuar: " R
[ "${R,,}" = borrar ] || { echo "No se borro nada."; exit 0; }
systemctl start gestion-respaldo.service
cp "$(ls -t /var/backups/gestion/*.dump | head -1)" /var/backups/gestion/antes-de-borrar-$(date +%F-%H%M).copia
sql -c "truncate app.pacientes, app.citas, app.espera, app.odontogramas, app.atenciones, app.notas, app.tratamientos, app.pagos, app.consentimientos, app.ortodoncias, app.controles, app.imagenes, app.contactos, app.contactos_bajas, app.autorizaciones; insert into app.auditoria (accion, detalle) values ('pruebas_borradas', jsonb_build_object('pacientes', $n))"
echo "LISTO. La base quedo sin pacientes."
S
chmod 755 /usr/local/bin/borrar-pruebas

paso "6 de 6: comprobacion"
ok=
for i in $(seq 40); do
  if curl -fsS -m 3 http://127.0.0.1:9999/health >/dev/null 2>&1 && [ "$(curl -s -m 3 -o /dev/null -w '%{http_code}' -X POST http://127.0.0.1:3000/rpc/yo)" = 401 ]; then ok=1; break; fi
  sleep 1; done
[ -n "$ok" ] || { journalctl -u gestion-auth -u gestion-api -n 12 --no-pager -o cat; false; }
systemctl start gestion-respaldo.service

if [ "$(sql -d gestion -c 'select count(*) from app.perfiles where dueno')" = 0 ]; then
  echo; echo "Vamos a crear tu usuario, el primero del sistema."
  while :; do
    read -rp "Escribe tu correo: " M
    [[ $M =~ ^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]] || { echo "Ese correo no es valido, prueba otra vez."; continue; }
    read -rp "Es $M ? Escribe s y Enter: " R; [[ $R =~ ^[sSyY] ]] && break
  done
  K=$(sql -d gestion -v m="$M" <<'S'
set log_statement='none';
begin;
select app.clave_temporal() as k \gset
select app.nuevo_usuario(:'m', 'Administrador', :'k', true) as u \gset
insert into app.miembros (usuario, clinica, rol) select :'u'::uuid, id, 'admin_clinica' from app.clinicas limit 1;
insert into app.auditoria (sobre, accion) values (:'u'::uuid, 'instalacion');
commit;
select :'k';
S
)
  echo; echo "  Pagina:            https://$DOM"
  echo "  Correo:            ${M,,}"
  echo "  Clave temporal:    $K"
  echo; echo "  Sirve 72 horas y solo para el primer ingreso."
fi
rm -rf $T
echo; echo "LISTO. Para actualizar en adelante, escribe: actualizar"
