FROM debian:12-slim
RUN apt-get update \
 && apt-get install -y --no-install-recommends samba restic cron socat curl ca-certificates procps tzdata \
 && rm -rf /var/lib/apt/lists/*
COPY srv-file/smb.conf /etc/samba/smb.conf
COPY srv-file/backup.sh /usr/local/bin/backup.sh
COPY srv-file/crontab /etc/cron.d/backup
COPY srv-file/local-checks/ /usr/lib/check_mk_agent/local/
COPY srv-file/entrypoint.sh /entrypoint.sh
RUN chmod 755 /usr/local/bin/backup.sh /entrypoint.sh /usr/lib/check_mk_agent/local/* \
 && chmod 644 /etc/cron.d/backup && mkdir -p /var/lib/backup
ENTRYPOINT ["/entrypoint.sh"]
