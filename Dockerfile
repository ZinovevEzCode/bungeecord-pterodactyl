# syntax=docker/dockerfile:1.7

# Pterodactyl yolk-compatible Java 21 runtime with baked-in BungeeCord + Pangolin Newt.
FROM --platform=$TARGETOS/$TARGETARCH eclipse-temurin:21-jdk

LABEL org.opencontainers.image.title="bungeecord-pterodactyl"
LABEL org.opencontainers.image.description="Java 21 + BungeeCord + Pangolin Newt for Pterodactyl"
LABEL org.opencontainers.image.source="https://github.com/ZinovevEzCode/bungeecord-pterodactyl"
LABEL org.opencontainers.image.licenses="MIT"

ARG TARGETARCH
ARG NEWT_VERSION=1.16.0
ARG BUNGEE_CHANNEL=lastStableBuild

ENV DEBIAN_FRONTEND=noninteractive \
    USER=container \
    HOME=/home/container \
    TZ=UTC

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        fontconfig \
        git \
        iproute2 \
        libfreetype6 \
        libstdc++6 \
        lsof \
        openssl \
        sqlite3 \
        tar \
        tzdata \
        unzip \
    && rm -rf /var/lib/apt/lists/* \
    && useradd -d /home/container -m container \
    && mkdir -p /opt/bungee /usr/local/bin

# Pangolin site connector (userspace WireGuard — works without CAP_NET_ADMIN).
RUN arch="${TARGETARCH:-amd64}" \
    && curl -fL --retry 5 --retry-delay 2 --connect-timeout 20 --max-time 180 \
      -o /usr/local/bin/newt \
      "https://github.com/fosrl/newt/releases/download/${NEWT_VERSION}/newt_linux_${arch}" \
    && chmod +x /usr/local/bin/newt \
    && test "$(wc -c < /usr/local/bin/newt)" -gt 1000000

# Official BungeeCord from Jenkins. Validate ZIP magic so we never ship an HTML error page.
RUN set -eu \
    && url="https://ci.md-5.net/job/BungeeCord/${BUNGEE_CHANNEL}/artifact/bootstrap/target/BungeeCord.jar" \
    && echo "Downloading ${url}" \
    && curl -fL --retry 8 --retry-delay 3 --connect-timeout 20 --max-time 180 \
         -o /opt/bungee/BungeeCord.jar "${url}" \
    && test -s /opt/bungee/BungeeCord.jar \
    && test "$(wc -c < /opt/bungee/BungeeCord.jar)" -gt 100000 \
    && unzip -t /opt/bungee/BungeeCord.jar \
    && echo "${BUNGEE_CHANNEL}" > /opt/bungee/BUILD.txt \
    && chmod 0644 /opt/bungee/BungeeCord.jar

COPY --chmod=0755 entrypoint.sh /entrypoint.sh
COPY --chmod=0644 newt-supervisor.sh /usr/local/bin/newt-supervisor.sh

USER container
WORKDIR /home/container

ENTRYPOINT ["/entrypoint.sh"]
