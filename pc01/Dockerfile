# Arbeitsplatz-PC fuer die Abnahmetests: greift wie ein Mitarbeiter auf Freigabe und Intranet zu
FROM debian:12-slim
RUN apt-get update \
 && apt-get install -y --no-install-recommends smbclient curl \
 && rm -rf /var/lib/apt/lists/*
CMD ["sleep", "infinity"]
