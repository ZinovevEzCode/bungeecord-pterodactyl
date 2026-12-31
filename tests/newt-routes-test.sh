#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source ./newt-supervisor.sh
declare -A running=() pids=()
clear_newt_regions
NEWT_ID=main
NEWT_SECRET=primary
PANGOLIN_ENDPOINT=https://pl.example.org
file=$(mktemp)
trap 'for pid in "${pids[@]}"; do kill "$pid" 2>/dev/null || true; done; wait || true; rm -f "$file"' EXIT
newt_supervise() {
  [[ "$NEWT_ID" == "${1,,}-id" && "$NEWT_SECRET" == *-secret && "$PORT" == 0 ]]
  [[ ! -v DOCKER_SOCKET && ! -v UPDOWN_SCRIPT ]]
  trap 'exit 0' TERM
  while true; do sleep 0.05; done
}
snapshot() { printf '%s\n' ANDLINE-1 "$@" END > "$file"; }
ru2='ru2 https://ru2.example.org ru2-id ru2-secret'
fi='fi https://fi.example.org fi-id fi-secret'
snapshot "$ru2"
newt_reconcile "$file"
original=${pids[RU2]}
sleep 0.1
snapshot "$fi" "$ru2"
newt_reconcile "$file"
second=${pids[FI]}
sleep 0.1
[[ "$original" == "${pids[RU2]}" ]]
for bad in "$fi" 'ru2 https://elsewhere.test other primary' 'de http://invalid foo bar' 'zz https://z.test foo fi-secret'; do
  snapshot "$fi" "$bad"
  if newt_reconcile "$file"; then exit 1; fi
  kill -0 "$original" "$second"
done
printf 'ANDLINE-1\n' > "$file"
if newt_reconcile "$file"; then exit 1; fi
snapshot "$fi"
newt_reconcile "$file"
kill -0 "$second"
! kill -0 "$original" 2>/dev/null
snapshot
newt_reconcile "$file"
[[ ${#running[@]} == 0 ]]
echo 'OK: independent start, unchanged neighbours, invalid snapshot, removal'
(
  NEWT_SECRET_RU=partial
  export_newt_reservations
  [[ $ANDLINE_NEWT_PL_RESERVED == 1 && $ANDLINE_NEWT_RU_RESERVED == 1 && $ANDLINE_NEWT_RU2_RESERVED == 0 ]]
  snapshot 'pl https://new.example.org pl-id pl-secret' 'ru https://other.example.org ru-id ru-secret'
  if newt_reconcile "$file"; then exit 1; fi
  unset NEWT_ID NEWT_SECRET NEWT_SECRET_RU
  export_newt_reservations
  [[ $ANDLINE_NEWT_PL_RESERVED == 0 && $ANDLINE_NEWT_RU_RESERVED == 0 ]]
  newt_reconcile "$file"
  sleep 0.1
  kill -0 "${pids[PL]}" "${pids[RU]}"
  snapshot
  newt_reconcile "$file"
)
echo 'OK: reserved and managed PL/RU'

export ANDLINE_NEWT_STATE="$(mktemp -d)"
watch_newt_routes "$file" &
watcher=$!
trap 'kill "$watcher" 2>/dev/null || true; wait || true; rm -f "$file"; rm -rf "$ANDLINE_NEWT_STATE"' EXIT
for i in {1..100}; do [[ -s "$ANDLINE_NEWT_STATE/applied" ]] && break; sleep 0.05; done
[[ "$(cat "$ANDLINE_NEWT_STATE/applied")" == "$(sha256sum < "$file" | cut -d" " -f1)" ]]
echo 'OK: applied snapshot acknowledged'
