FROM debian:12-slim
RUN apt-get update \
 && apt-get install -y --no-install-recommends nginx socat curl procps tzdata \
 && rm -rf /var/lib/apt/lists/*
COPY srv-web/index.html /var/www/html/index.html
COPY srv-web/local-checks/ /usr/lib/check_mk_agent/local/
RUN chmod 755 /usr/lib/check_mk_agent/local/* \
 && sed -i 's/# server_tokens off;/server_tokens off;/' /etc/nginx/nginx.conf
CMD nginx && exec socat TCP-LISTEN:6556,reuseaddr,fork EXEC:/usr/bin/check_mk_agent
