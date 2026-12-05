#!/bin/bash
set -euo pipefail

# Kennwoerter fuer den Cronjob ablegen (cron gibt die Umgebung nicht weiter)
printf 'RESTIC_PASSWORD=%q\nREST_PASSWORD=%q\n' "$RESTIC_PASSWORD" "$REST_PASSWORD" > /etc/backup.env
chmod 600 /etc/backup.env

# Samba-Benutzerin ohne Shell-Zugang
id anna >/dev/null 2>&1 || useradd -M -s /usr/sbin/nologin anna
printf '%s\n%s\n' "$SMB_PASSWORD_ANNA" "$SMB_PASSWORD_ANNA" | smbpasswd -s -a anna >/dev/null

# Beispieldaten der Firma
mkdir -p /srv/daten/vertrieb /srv/daten/verwaltung
[ -f /srv/daten/vertrieb/Kundenliste.csv ] || {
  printf 'Kunde;Ort;Ansprechpartner\nMueller GmbH;Koeln;Herr Mueller\nSchmidt AG;Bonn;Frau Schmidt\n' > /srv/daten/vertrieb/Kundenliste.csv
  printf 'Angebot 2026-041: 12 Notebooks, 3 Drucker\n' > /srv/daten/vertrieb/Angebot-2026-041.txt
  printf 'Rechnungseingang Dezember 2026\n' > /srv/daten/verwaltung/Rechnungen-12-2026.txt
}
chown -R anna:anna /srv/daten

cron
smbd -D
# Checkmk-Agent im Pull-Modus auf Port 6556 (im Container ohne systemd, siehe README)
exec socat TCP-LISTEN:6556,reuseaddr,fork EXEC:/usr/bin/check_mk_agent
