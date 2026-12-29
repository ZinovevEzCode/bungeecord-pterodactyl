#!/bin/bash
set -euo pipefail

TZ="${TZ:-UTC}"
export TZ

INTERNAL_IP="$(ip route get 1 2>/dev/null | awk '{print $(NF-2); exit}' || true)"
export INTERNAL_IP

cd /home/container || exit 1

is_valid_jar() {
  local file="$1"
  local size magic
  [[ -f "$file" ]] || return 1
  size="$(wc -c < "$file" | tr -d ' ')"
  [[ "$size" -gt 100000 ]] || return 1
  magic="$(od -An -tx1 -N4 "$file" 2>/dev/null | tr -d ' \n')"
  [[ "$magic" == "504b0304" ]]
}

ensure_server_jar() {
  local dest="/home/container/${SERVER_JARFILE:-bungeecord.jar}"
  local baked="/opt/bungee/BungeeCord.jar"

  if is_valid_jar "$dest"; then
    printf "\033[1m\033[33mcontainer@pterodactyl~ \033[0musing %s (%s bytes)\n" "$dest" "$(wc -c < "$dest" | tr -d ' ')"
    return
  fi

  if [[ -e "$dest" ]]; then
    printf "\033[1m\033[31mcontainer@pterodactyl~ \033[0m%s is missing or corrupt — restoring from image\n" "$dest"
  else
    printf "\033[1m\033[33mcontainer@pterodactyl~ \033[0m%s not found — copying baked-in BungeeCord.jar\n" "$dest"
  fi

  if ! is_valid_jar "$baked"; then
    printf "\033[1m\033[31mcontainer@pterodactyl~ \033[0mERROR: image is missing a valid /opt/bungee/BungeeCord.jar\n"
    exit 1
  fi

  cp -f "$baked" "$dest"
}

source /usr/local/bin/newt-supervisor.sh

ensure_server_jar

printf "\033[1m\033[33mcontainer@pterodactyl~ \033[0mjava -version\n"
java -version

# Only expose supervisor liveness and reserved slots to Bridge, never Egg credentials.
ANDLINE_NEWT_STATE="$(mktemp -d /tmp/andline-routes.XXXXXXXX)" || ANDLINE_NEWT_STATE=''
export ANDLINE_NEWT_STATE
export ANDLINE_NEWT_RU2_RESERVED=0
if [[ -n "${NEWT_ID_RU2:-}${NEWT_SECRET_RU2:-}${PANGOLIN_ENDPOINT_RU2:-}" ]]; then
  export ANDLINE_NEWT_RU2_RESERVED=1
fi
watch_newt_routes /home/container/newt-routes.conf &
export ANDLINE_NEWT_WATCH_PID=$!
start_newt_tunnels

PARSED="$(echo "${STARTUP}" | sed -e 's/{{/${/g' -e 's/}}/}/g' | eval echo "$(cat -)")"
printf "\033[1m\033[33mcontainer@pterodactyl~ \033[0m%s\n" "$PARSED"
# shellcheck disable=SC2086
exec env ${PARSED}
