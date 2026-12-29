#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source ./newt-supervisor.sh
# Replace the infinite supervisor with a finite observation of its environment.
newt_supervise() {
  printf '%s|%s|%s|%s|%s\n' "$1" "$PANGOLIN_ENDPOINT" "$NEWT_ID" "$NEWT_SECRET" "${CONFIG_FILE:-default}"
}
export PANGOLIN_ENDPOINT=https://pl.example NEWT_ID=pl-id NEWT_SECRET=pl-secret
export CONFIG_FILE=/tmp/legacy-config.json
unset PANGOLIN_ENDPOINT_RU NEWT_ID_RU NEWT_SECRET_RU
out="$(start_newt_primary; start_newt_ru; wait)"
grep -Fq 'primary|https://pl.example|pl-id|pl-secret|/tmp/legacy-config.json' <<<"$out"
grep -Fq '[newt:RU] disabled' <<<"$out"
export PANGOLIN_ENDPOINT_RU=https://ru.example NEWT_ID_RU=ru-id NEWT_SECRET_RU=ru-secret
out="$(start_newt_primary; start_newt_ru; wait)"
grep -Fq 'primary|https://pl.example|pl-id|pl-secret|/tmp/legacy-config.json' <<<"$out"
grep -Eq 'RU\|https://ru.example\|ru-id\|ru-secret\|/tmp/andline-newt-ru\.[^/]+/config.json' <<<"$out"
[[ "$NEWT_ID" == pl-id && "$CONFIG_FILE" == /tmp/legacy-config.json ]]
export PANGOLIN_ENDPOINT_RU=https://pl.example/ NEWT_ID_RU=pl-id
out="$(start_newt_ru; wait)"
grep -Fq 'duplicate primary site' <<<"$out"
export NEWT_SECRET_RU=
out="$(start_newt_ru; wait)"
grep -Fq 'incomplete credentials' <<<"$out"
unset PANGOLIN_ENDPOINT NEWT_ID NEWT_SECRET
export PANGOLIN_ENDPOINT_RU=https://ru.example NEWT_ID_RU=ru-id NEWT_SECRET_RU=ru-secret
out="$(start_newt_primary; start_newt_ru; wait)"
grep -Fq 'primary] skipped' <<<"$out"
grep -Fq 'RU|https://ru.example|ru-id|ru-secret|' <<<"$out"
echo 'Newt supervisor checks passed'
