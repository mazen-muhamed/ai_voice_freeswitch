# syntax=docker/dockerfile:1.6
FROM debian:bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    gnupg2 \
    lsb-release \
    wget \
    && rm -rf /var/lib/apt/lists/*

RUN --mount=type=secret,id=sw_token \
  TOKEN="$(tr -d '\r\n' < /run/secrets/sw_token)" && \
  curl -sSf -u "signalwire:${TOKEN}" "https://freeswitch.signalwire.com/repo/deb/debian-release/signalwire-freeswitch-repo.gpg" -o /tmp/sw.gpg && \
  (gpg --dearmor -o /usr/share/keyrings/signalwire-freeswitch-repo.gpg /tmp/sw.gpg 2>/dev/null || cp /tmp/sw.gpg /usr/share/keyrings/signalwire-freeswitch-repo.gpg) && \
  rm -f /tmp/sw.gpg && \
  printf "machine freeswitch.signalwire.com login signalwire password %s\n" "${TOKEN}" > /etc/apt/auth.conf.d/signalwire.conf && \
  chmod 600 /etc/apt/auth.conf.d/signalwire.conf && \
  echo "deb [signed-by=/usr/share/keyrings/signalwire-freeswitch-repo.gpg] https://freeswitch.signalwire.com/repo/deb/debian-release/ bookworm main" > /etc/apt/sources.list.d/freeswitch.list && \
  apt-get update && apt-get install -y --no-install-recommends freeswitch-meta-all && \
  rm -f /etc/apt/auth.conf.d/signalwire.conf && \
  rm -rf /var/lib/apt/lists/*

WORKDIR /usr/local/freeswitch

ENV BACKEND_URL=http://your-backend-url

COPY conf /usr/local/freeswitch/conf
COPY dialplan /usr/local/freeswitch/conf/dialplan
COPY directory /usr/local/freeswitch/conf/directory
COPY scripts /usr/local/freeswitch/scripts
CMD ["/usr/bin/freeswitch", "-nf"]