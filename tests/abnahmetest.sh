#!/usr/bin/env bash
# Abnahmetest: Grundbetrieb, Dateifreigabe, Intranet, Datensicherung, Wiederherstellung, Alarmierung.
# Jede Pruefung meldet PASS oder FAIL, die Ausgabe landet in nachweise/abnahmetest.txt.
# Mit SCREENSHOTS=1 werden an den wichtigen Stellen Bildschirmfotos von Checkmk und Mailpit erstellt.
set -uo pipefail
export MSYS_NO_PATHCONV=1   # Git Bash: Linux-Pfade wie /srv/daten unveraendert an docker uebergeben
cd "$(dirname "$0")/.."
set -a; . ./.env; set +a
mkdir -p nachweise
exec > >(tee nachweise/abnahmetest.txt) 2>&1

pass=0; fail=0
check() {  # check "Beschreibung" befehl...
  local name=$1; shift
  if "$@"; then echo "PASS  $name"; pass=$((pass + 1)); else echo "FAIL  $name"; fail=$((fail + 1)); fi
}
section() { printf '\n== %s\n' "$*"; }
dc() { docker compose exec -T "$@"; }
not() { ! "$@"; }

# Checkmk ueber Livestatus abfragen
lq() { dc checkmk su - cmk -c lq | tr -d '\r'; }
svc() { printf 'GET services\nColumns: state plugin_output\nFilter: host_name = %s\nFilter: description = %s\n' "$1" "$2" | lq; }
recheck() { local t; t=$(date +%s); printf 'COMMAND [%s] SCHEDULE_FORCED_SVC_CHECK;%s;Check_MK;%s\n\n' "$t" "$1" "$t" | lq; }
expect_state() {  # expect_state host dienst status(0=OK,1=WARN,2=CRIT), wartet bis zu 2 Minuten
  local s=""
  for _ in $(seq 1 24); do
    recheck "$1"; sleep 5
    s=$(svc "$1" "$2")
    [ "${s%%;*}" = "$3" ] && { echo "      Checkmk $1 / $2: ${s#*;}"; return 0; }
  done
  echo "      Checkmk $1 / $2: ${s#*;}"; return 1
}
shot() { [ "${SCREENSHOTS:-0}" = 1 ] && python scripts/screenshots.py "$@"; return 0; }

# restic auf srv-file gegen srv-backup oder offsite
restic_on() {  # restic_on srv-backup|offsite befehl...
  local ziel=$1; shift
  dc srv-file bash -c 'set -a; . /etc/backup.env; ziel=$1; shift; restic -r "rest:http://backup:${REST_PASSWORD}@${ziel}:8000/srv-file" "$@"' _ "$ziel" "$@"
}
smb() { docker compose exec -T -e USER="$1" -e PASSWD="$2" pc01 smbclient //srv-file/daten -m SMB3 -c "$3"; }
mails() { curl -s http://localhost:8025/api/v1/messages | python -c 'import sys, json; print(json.load(sys.stdin)["total"])'; }

echo "Abnahmetest IT-Betrieb, $(date '+%d.%m.%Y %H:%M')"

section "1 Grundbetrieb"
check "Alle 7 Container laufen" test "$(docker compose ps --status running -q | wc -l)" -eq 7
for _ in $(seq 1 30); do  # nach dem Aktivieren startet der Checkmk-Kern neu
  hosts=$(printf 'GET hosts\nColumns: name state\n' | lq)
  [ "$(echo "$hosts" | grep -c ';')" -eq 4 ] && break; sleep 5
done
echo "$hosts" | sed 's/^/      /'
check "Checkmk: alle 4 Hosts erreichbar (UP)" test "$(echo "$hosts" | grep -c ';0$')" -eq 4
for h in srv-file srv-web; do recheck "$h"; done; sleep 10
probleme=$(printf 'GET services\nColumns: host_name description state\nFilter: state > 0\n' | lq)
anzahl=$(printf 'GET services\nStats: state >= 0\n' | lq)
check "Checkmk: alle $anzahl Dienste OK" test -z "$probleme" -a "${anzahl:-0}" -gt 0
shot 01-dashboard "/cmk/check_mk/dashboard.py?name=main"
shot 02-hosts "/cmk/check_mk/view.py?view_name=allhosts"
shot 03-dienste-srv-file "/cmk/check_mk/view.py?view_name=host&host=srv-file&site=cmk"

section "2 Dateifreigabe (Samba)"
check "Anna liest die Kundenliste von pc01" smb anna "$SMB_PASSWORD_ANNA" 'get vertrieb/Kundenliste.csv /tmp/k.csv'
check "Anna speichert eine neue Datei" smb anna "$SMB_PASSWORD_ANNA" 'put /etc/hostname vertrieb/notiz-pc01.txt'
check "Falsches Kennwort wird abgewiesen" not smb anna 'Falsch-123' 'ls'
check "Anonymer Zugriff wird abgewiesen" not dc pc01 smbclient //srv-file/daten -N -c ls

section "3 Intranet (nginx)"
check "pc01 oeffnet das Intranet" sh -c "docker compose exec -T pc01 curl -sf http://srv-web/ | grep -q 'Intranet der Firma'"
check "Server-Header ohne Versionsnummer" sh -c "docker compose exec -T pc01 curl -sI http://srv-web/ | tr -d '\r' | grep -qx 'Server: nginx'"

section "4 Datensicherung (restic, 3-2-1)"
check "Sicherungslauf ohne Fehler" sh -c 'docker compose exec -T srv-file backup.sh > nachweise/sicherungslauf.txt 2>&1'
tail -1 nachweise/sicherungslauf.txt | sed 's/^/      /'
check "Sicherung auf srv-backup vorhanden" bash -c "$(declare -f dc restic_on); restic_on srv-backup snapshots --compact | tee nachweise/snapshots-srv-backup.txt | grep -q srv-file"
check "Kopie auf offsite vorhanden" bash -c "$(declare -f dc restic_on); restic_on offsite snapshots --compact | tee nachweise/snapshots-offsite.txt | grep -q srv-file"
check "Sicherung ist verschluesselt (Klartext nicht auf srv-backup)" not dc srv-backup grep -rq 'Mueller GmbH' /data
check "offsite ist append-only: Loeschen wird verweigert" not bash -c "$(declare -f dc restic_on); restic_on offsite forget latest > nachweise/offsite-loeschversuch.txt 2>&1"
grep -m1 -i 'denied\|forbidden\|error' nachweise/offsite-loeschversuch.txt | sed 's/^/      /'
check "Checkmk: Datensicherung OK" expect_state srv-file Datensicherung 0

section "5 Wiederherstellung"
vorher=$(dc srv-file sha256sum /srv/daten/vertrieb/Kundenliste.csv | cut -d' ' -f1)
echo "      SHA256 vorher:  $vorher"
dc srv-file rm /srv/daten/vertrieb/Kundenliste.csv
check "Kundenliste versehentlich geloescht" not dc srv-file test -f /srv/daten/vertrieb/Kundenliste.csv
restic_on srv-backup restore latest --target / --include /srv/daten/vertrieb/Kundenliste.csv > nachweise/wiederherstellung.txt 2>&1
nachher=$(dc srv-file sha256sum /srv/daten/vertrieb/Kundenliste.csv | cut -d' ' -f1)
echo "      SHA256 nachher: $nachher"
check "Aus srv-backup wiederhergestellt, Pruefsumme identisch" test -n "$vorher" -a "$vorher" = "$nachher"

docker compose stop srv-backup >/dev/null 2>&1
echo "      srv-backup gestoppt (Ausfall des Backup-Servers)"
restic_on offsite restore latest --target /tmp/notfall --include /srv/daten > nachweise/wiederherstellung-offsite.txt 2>&1
notfall=$(dc srv-file sha256sum /tmp/notfall/srv/daten/vertrieb/Kundenliste.csv 2>/dev/null | cut -d' ' -f1)
check "Bei Ausfall von srv-backup aus offsite wiederhergestellt" test -n "$vorher" -a "$vorher" = "$notfall"
docker compose start srv-backup >/dev/null 2>&1
dc srv-file rm -rf /tmp/notfall

section "6 Alarmierung (Checkmk und E-Mail)"
mails_vorher=$(mails)
dc srv-web nginx -s stop
echo "      nginx auf srv-web gestoppt"
check "Intranet ausgefallen: Checkmk meldet CRIT" expect_state srv-web Intranet-Webseite 2
shot 04-alarm-intranet "/cmk/check_mk/view.py?view_name=svcproblems"
for _ in $(seq 1 24); do [ "$(mails)" -gt "$mails_vorher" ] && break; sleep 5; done
check "Alarm-E-Mail an it-admin@firma.internal zugestellt" test "$(mails)" -gt "$mails_vorher"
curl -s http://localhost:8025/api/v1/messages | python -c 'import sys, json; [print("      Mail:", m["Subject"]) for m in json.load(sys.stdin)["messages"][:1]]'
shot 05-alarm-mail "http://localhost:8025/view/latest"
dc srv-web nginx
check "nginx neu gestartet: Checkmk meldet wieder OK" expect_state srv-web Intranet-Webseite 0

dc srv-file pkill -x smbd
echo "      Samba auf srv-file gestoppt"
check "Samba ausgefallen: Checkmk meldet CRIT" expect_state srv-file "Samba Dateifreigabe" 2
dc srv-file smbd -D
check "Samba neu gestartet: Checkmk meldet wieder OK" expect_state srv-file "Samba Dateifreigabe" 0

dc srv-file dd if=/dev/zero of=/srv/daten/fuellung.bin bs=1M count=59 status=none
echo "      Datenplatte mit 59 MB gefuellt"
check "Datenplatte ueber 90 %: Checkmk meldet CRIT" expect_state srv-file "Datenplatte /srv/daten" 2
shot 06-alarm-datenplatte "/cmk/check_mk/view.py?view_name=svcproblems"
dc srv-file rm /srv/daten/fuellung.bin
check "Platz freigegeben: Checkmk meldet wieder OK" expect_state srv-file "Datenplatte /srv/daten" 0

dc srv-file sh -c 'echo $(( $(date +%s) - 3 * 86400 )) > /var/lib/backup/last_success'
echo "      Simulation: letzte erfolgreiche Sicherung vor 3 Tagen"
check "Sicherung veraltet: Checkmk meldet CRIT" expect_state srv-file Datensicherung 2
shot 07-alarm-datensicherung "/cmk/check_mk/view.py?view_name=svcproblems"
dc srv-file backup.sh > /dev/null 2>&1
check "Neue Sicherung: Checkmk meldet wieder OK" expect_state srv-file Datensicherung 0
shot 08-alle-alarme-behoben "/cmk/check_mk/view.py?view_name=allhosts"

printf '\nErgebnis: %d von %d Pruefungen bestanden\n' "$pass" $((pass + fail))
[ "$fail" -eq 0 ]
