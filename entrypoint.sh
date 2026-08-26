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

start_newt() {
  if [[ -z "${NEWT_ID:-}" || -z "${NEWT_SECRET:-}" || -z "${PANGOLIN_ENDPOINT:-}" ]]; then
    printf "\033[1m\033[33mcontainer@pterodactyl~ \033[0mnewt skipped (set NEWT_ID, NEWT_SECRET, PANGOLIN_ENDPOINT)\n"
    return
  fi

  printf "\033[1m\033[33mcontainer@pterodactyl~ \033[0mnewt connecting to %s\n" "${PANGOLIN_ENDPOINT}"
  (
    while true; do
      /usr/local/bin/newt || true
      echo "[newt] exited, restarting in 5s"
      sleep 5
    done
  ) &
}

ensure_server_jar

printf "\033[1m\033[33mcontainer@pterodactyl~ \033[0mjava -version\n"
java -version

start_newt

PARSED="$(echo "${STARTUP}" | sed -e 's/{{/${/g' -e 's/}}/}/g' | eval echo "$(cat -)")"
printf "\033[1m\033[33mcontainer@pterodactyl~ \033[0m%s\n" "$PARSED"
# shellcheck disable=SC2086
exec env ${PARSED}
