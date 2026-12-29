#!/bin/bash
set -euo pipefail
shopt -s inherit_errexit
cd "$(dirname "$0")/.."
source ./newt-supervisor.sh
clear_newt_regions

# Replace the infinite loop. No real credentials or network connections.
newt_supervise() {
  local slot="$1" dir="${CONFIG_FILE%/*}"
  if [[ -v NEWT_SECRET_RU || -v NEWT_SECRET_RU2 || -v NEWT_ID_RU || -v NEWT_ID_RU2 ||
        -v PANGOLIN_ENDPOINT_RU || -v PANGOLIN_ENDPOINT_RU2 ]]; then
    echo 'unexpected sibling environment'
    return 1
  fi
  if [[ "$slot" == primary ]]; then
    [[ "$CONFIG_FILE" == /tmp/legacy-config.json && "$HEALTH_FILE" == /tmp/primary-health ]]
  else
    [[ "$dir" == /tmp/andline-newt-${slot,,}.* && "$(stat -c %a "$dir")" == 700 ]]
    [[ "$HEALTH_FILE" == "$dir/healthy" && "$CONFIG_FILE" == "$dir/config.json" ]]
    [[ "$PORT" == 0 && "$USE_NATIVE_INTERFACE" == false && "$USE_NATIVE_MAIN_INTERFACE" == false ]]
    [[ ! -v NEWT_PROVISIONING_KEY && ! -v DOCKER_SOCKET && ! -v UPDOWN_SCRIPT ]]
    [[ "$NEWT_PPROF_ENABLED" == false && "$NEWT_METRICS_OTLP_ENABLED" == false ]]
  fi
  [[ "$NEWT_SECRET" == "${NEWT_ID%-id}-secret" ]]
  printf 'started %s %s %s %s\n' "$slot" "$PANGOLIN_ENDPOINT" "$NEWT_ID" "$dir"
}

check_launch() {
  out="$(start_newt_tunnels; wait; [[ ! -v NEWT_SECRET_RU2 && ! -v NEWT_SECRET_RU ]])"
  [[ "$out" != *-secret* && "$out" != *'unexpected sibling environment'* ]]
  [[ "$(grep -c '^started ' <<<"$out" || :)" == "$#" ]]
  local slot dir
  for slot in "$@"; do
    case "$slot" in
      primary) grep -Fxq 'started primary https://pl.example pl-id /tmp' <<<"$out" ;;
      RU|RU2)
        grep -Fq "started $slot https://${slot,,}.example ${slot,,}-id /tmp/andline-newt-${slot,,}." <<<"$out"
        dir="$(awk -v slot="$slot" '$1=="started" && $2==slot {print $5}' <<<"$out")"
        [[ -n "$dir" && ! -e "$dir" ]]
        ;;
    esac
  done
}

export CONFIG_FILE=/tmp/legacy-config.json HEALTH_FILE=/tmp/primary-health
export NEWT_PROVISIONING_KEY=legacy DOCKER_SOCKET=legacy UPDOWN_SCRIPT=legacy PORT=12345
export PANGOLIN_ENDPOINT=https://pl.example NEWT_ID=pl-id NEWT_SECRET=pl-secret
check_launch primary
grep -Fq '[newt:RU2] disabled' <<<"$out"

export PANGOLIN_ENDPOINT_RU=https://ru.example NEWT_ID_RU=ru-id NEWT_SECRET_RU=ru-secret
check_launch primary RU
export PANGOLIN_ENDPOINT_RU2=https://ru2.example NEWT_ID_RU2=ru2-id NEWT_SECRET_RU2=ru2-secret
check_launch primary RU RU2
[[ "$NEWT_ID" == pl-id && "$CONFIG_FILE" == /tmp/legacy-config.json ]]

for field in PANGOLIN_ENDPOINT_RU2 NEWT_ID_RU2 NEWT_SECRET_RU2; do
  ( unset "$field"; check_launch primary RU; grep -Fq '[newt:RU2] incomplete' <<<"$out" )
done
for invalid in http://ru2.example https://ru2.example/v1 https://user@ru2.example; do
  ( export PANGOLIN_ENDPOINT_RU2="$invalid"; check_launch primary RU; grep -Fq '[newt:RU2] invalid' <<<"$out" )
done
for slot in pl ru; do
  ( export NEWT_ID_RU2="$slot-id"; check_launch primary RU; grep -Fq '[newt:RU2] reused' <<<"$out" )
  ( export NEWT_SECRET_RU2="$slot-secret"; check_launch primary RU; grep -Fq '[newt:RU2] reused' <<<"$out" )
done
( export PANGOLIN_ENDPOINT_RU=https://pl.example/ NEWT_ID_RU=pl-id
  check_launch primary RU2; grep -Fq '[newt:RU] duplicate primary site' <<<"$out" )
( unset NEWT_SECRET_RU; check_launch primary RU2; grep -Fq '[newt:RU] incomplete' <<<"$out" )
unset PANGOLIN_ENDPOINT NEWT_ID NEWT_SECRET
check_launch RU RU2
grep -Fq 'primary] skipped' <<<"$out"
unset PANGOLIN_ENDPOINT_RU NEWT_ID_RU NEWT_SECRET_RU
check_launch RU2
clear_newt_regions
check_launch
echo 'Newt supervisor checks passed'
