#!/usr/bin/env bash
# Baut das Lab auf: Kennwoerter erzeugen, Container starten, Backup-Ziele einrichten,
# Checkmk-Agenten verteilen, Hosts per REST-API anlegen, erste Sicherung ausfuehren.
set -euo pipefail
cd "$(dirname "$0")/.."

step() { printf '\n== %s\n' "$*"; }

step "Kennwoerter"
if [ ! -f .env ]; then
  gen() { head -c 24 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 24; }
  {
    echo "CMK_PASSWORD=$(gen)"
    echo "RESTIC_PASSWORD=$(gen)"
    echo "REST_PASSWORD=$(gen)"
    echo "SMB_PASSWORD_ANNA=$(gen)"
  } > .env
  chmod 600 .env
  echo ".env mit zufaelligen Kennwoertern angelegt (nicht im Repository)"
else
  echo ".env vorhanden, wird weiterverwendet"
fi
set -a; . ./.env; set +a

step "Container bauen und starten"
docker compose up -d --build

step "Warten auf Checkmk"
for i in $(seq 1 180); do
  curl -sf -o /dev/null http://localhost:8080/cmk/check_mk/login.py && break
  [ "$i" = 180 ] && { echo "Checkmk startet nicht"; exit 1; }
  sleep 5
done
echo "Checkmk erreichbar: http://localhost:8080/cmk/"

step "Backup-Ziele: Benutzer 'backup' auf srv-backup und offsite"
for s in srv-backup offsite; do
  docker compose exec -T "$s" create_user backup "$REST_PASSWORD" >/dev/null
done
docker compose restart srv-backup offsite >/dev/null

step "Checkmk-Agent auf srv-file und srv-web installieren"
mkdir -p .build
MSYS_NO_PATHCONV=1 docker compose cp checkmk:/omd/sites/cmk/share/check_mk/agents/check_mk_agent.linux .build/check_mk_agent
for h in srv-file srv-web; do
  MSYS_NO_PATHCONV=1 docker compose cp .build/check_mk_agent "$h:/usr/bin/check_mk_agent"
  MSYS_NO_PATHCONV=1 docker compose exec -T "$h" chmod 755 /usr/bin/check_mk_agent
  echo "$h: Agent $(docker compose exec -T "$h" check_mk_agent | awk '/^Version:/ {print $2}')"
done

step "Erste Sicherung"
docker compose exec -T srv-file backup.sh

step "Checkmk per REST-API einrichten"
API=http://localhost:8080/cmk/check_mk/api/1.0
api() {  # api METHODE PFAD [JSON] [weitere curl-Optionen]
  local m=$1 p=$2 d=${3:-}; shift 3 || shift $#
  curl -sS -u "cmkadmin:$CMK_PASSWORD" -X "$m" "$API$p" \
    -H 'Accept: application/json' -H 'Content-Type: application/json' \
    ${d:+--data "$d"} "$@"
}

# E-Mail-Adresse fuer Alarme, Mailpit faengt alle Mails ab
etag=$(api GET /objects/user_config/cmkadmin "" -D - -o /dev/null | tr -d '\r' | awk -F': ' 'tolower($1)=="etag"{print $2}')
api PUT /objects/user_config/cmkadmin '{"contact_options":{"email":"it-admin@firma.internal"},"contactgroups":["all"]}' -H "If-Match: $etag" -o /dev/null

add_host() {  # name ip [no-agent]
  # Kontaktgruppe "all": cmkadmin bekommt die Alarm-E-Mails fuer Host und Dienste
  local attrs="{\"ipaddress\":\"$2\",\"contactgroups\":{\"groups\":[\"all\"],\"use\":true,\"use_for_services\":true}"
  [ "${3:-}" = no-agent ] && attrs+=',"tag_agent":"no-agent"'
  attrs+='}'
  api POST /domain-types/host_config/collections/all \
    "{\"host_name\":\"$1\",\"folder\":\"/\",\"attributes\":$attrs}" -o /dev/null -w "$1: HTTP %{http_code}\n"
}
add_host srv-file 10.20.0.21
add_host srv-web 10.20.0.22
add_host srv-backup 10.20.0.30 no-agent
add_host offsite 10.99.0.10 no-agent

# Dienste erkennen: tabula_rasa sucht neu und uebernimmt alle gefundenen Dienste
for h in srv-file srv-web srv-backup offsite; do
  api POST /domain-types/service_discovery_run/actions/start/invoke \
    "{\"host_name\":\"$h\",\"mode\":\"tabula_rasa\"}" -o /dev/null
  api GET "/objects/service_discovery_run/$h/actions/wait-for-completion/invoke" "" \
    -m 120 -o /dev/null -w "Diensterkennung $h: HTTP %{http_code}\n"
done

api POST /domain-types/activation_run/actions/activate-changes/invoke \
  '{"redirect":false,"sites":["cmk"],"force_foreign_changes":true}' -H 'If-Match: *' -o /dev/null -w "Aenderungen aktivieren: HTTP %{http_code}\n"

step "Fertig"
echo "Checkmk: http://localhost:8080/cmk/  Benutzer cmkadmin, Kennwort in .env (CMK_PASSWORD)"
echo "Mailpit: http://localhost:8025"
