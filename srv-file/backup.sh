#!/bin/bash
# Taegliche Sicherung von /srv/daten nach der 3-2-1-Regel:
# Original auf srv-file, verschluesselte Sicherung auf srv-backup, Kopie auf offsite (append-only)
set -euo pipefail
set -a; . /etc/backup.env; set +a

REPO="rest:http://backup:${REST_PASSWORD}@srv-backup:8000/srv-file"
OFFSITE="rest:http://backup:${REST_PASSWORD}@offsite:8000/srv-file"
log() { echo "$(date '+%F %T') $*"; }

restic -r "$REPO" cat config >/dev/null 2>&1 || { log "Repository auf srv-backup anlegen"; restic -r "$REPO" init; }

log "Sicherung nach srv-backup"
restic -r "$REPO" backup /srv/daten --host srv-file --tag taeglich

log "Alte Staende aufraeumen: 7 taegliche, 4 woechentliche, 6 monatliche behalten"
restic -r "$REPO" forget --host srv-file --keep-daily 7 --keep-weekly 4 --keep-monthly 6 --prune

log "Repository pruefen"
restic -r "$REPO" check

log "Kopie nach offsite"
export RESTIC_FROM_PASSWORD="$RESTIC_PASSWORD"
restic -r "$OFFSITE" cat config >/dev/null 2>&1 || restic -r "$OFFSITE" init --from-repo "$REPO" --copy-chunker-params
restic -r "$OFFSITE" copy --from-repo "$REPO"

date +%s > /var/lib/backup/last_success
log "Sicherung erfolgreich"
