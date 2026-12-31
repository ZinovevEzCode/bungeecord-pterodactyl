#!/bin/bash
# Newt supervisors are independent of each other and of the Java process.
newt_supervise() {
  local region="$1" child=''
  trap 'if [[ -n "$child" ]]; then kill "$child" 2>/dev/null || true; wait "$child" || true; fi; exit 0' TERM INT
  while true; do
    /usr/local/bin/newt &
    child=$!
    wait "$child" || true
    child=''
    printf '[newt:%s] exited, restarting in 5s\n' "$region"
    sleep 5 &
    child=$!
    wait "$child" || true
    child=''
  done
}

# Only the launcher needs the suffixed variables. Each Newt process uses
# the unqualified names for its own Site, including on every reconnect.
clear_newt_regions() {
  unset PANGOLIN_ENDPOINT_RU NEWT_ID_RU NEWT_SECRET_RU
  unset PANGOLIN_ENDPOINT_RU2 NEWT_ID_RU2 NEWT_SECRET_RU2
}

# Bridge receives flags before the startup script clears the legacy variables.
# A missing flag on older images means the slot must stay reserved.
export_newt_reservations() {
  export ANDLINE_NEWT_PL_RESERVED=0 ANDLINE_NEWT_RU_RESERVED=0 ANDLINE_NEWT_RU2_RESERVED=0
  if [[ -n "${NEWT_ID:-}${NEWT_SECRET:-}" ]]; then export ANDLINE_NEWT_PL_RESERVED=1; fi
  if [[ -n "${NEWT_ID_RU:-}${NEWT_SECRET_RU:-}" ]]; then export ANDLINE_NEWT_RU_RESERVED=1; fi
  if [[ -n "${NEWT_ID_RU2:-}${NEWT_SECRET_RU2:-}${PANGOLIN_ENDPOINT_RU2:-}" ]]; then
    export ANDLINE_NEWT_RU2_RESERVED=1
  fi
}

start_newt_primary() {
  if [[ -z "${NEWT_ID:-}" || -z "${NEWT_SECRET:-}" || -z "${PANGOLIN_ENDPOINT:-}" ]]; then
    echo '[newt:primary] skipped (set NEWT_ID, NEWT_SECRET, PANGOLIN_ENDPOINT)'
    return
  fi
  # Preserve the existing endpoint, credentials and Newt config resolution.
  echo '[newt:primary] starting existing tunnel'
  (clear_newt_regions; newt_supervise primary) &
}

start_newt_region() {
  local region="$1"
  local endpoint_key="PANGOLIN_ENDPOINT_${region}" id_key="NEWT_ID_${region}" secret_key="NEWT_SECRET_${region}"
  local endpoint="${2:-${!endpoint_key:-}}" id="${3:-${!id_key:-}}" secret="${4:-${!secret_key:-}}"

  if [[ -z "$endpoint" && -z "$id" && -z "$secret" ]]; then
    echo "[newt:$region] disabled"
    return
  fi
  if [[ -z "$endpoint" || -z "$id" || -z "$secret" ]]; then
    echo "[newt:$region] incomplete credentials; tunnel skipped"
    return
  fi
  local primary_endpoint="${PANGOLIN_ENDPOINT:-}"
  if [[ "${endpoint%/}" == "${primary_endpoint%/}" && "$id" == "${NEWT_ID:-}" ]]; then
    echo "[newt:$region] duplicate primary site; tunnel skipped"
    return
  fi

  # Fail closed for the new slot only. Never send a copied PL/RU secret
  # to the new endpoint, even if it has a different hostname.
  if [[ "$region" == RU2 && "${from_file:-}" != 1 ]]; then
    if [[ "$id" == "${NEWT_ID:-}" || "$secret" == "${NEWT_SECRET:-}" ||
          "$id" == "${NEWT_ID_RU:-}" || "$secret" == "${NEWT_SECRET_RU:-}" ]]; then
      echo '[newt:RU2] reused primary or RU credentials; tunnel skipped'
      return
    fi
    if [[ ! "$endpoint" =~ ^https://[a-zA-Z0-9][a-zA-Z0-9.-]*(:[0-9]{1,5})?/?$ ||
          "$id" == *[[:space:]]* || "$secret" == *[[:space:]]* ]]; then
      echo '[newt:RU2] invalid HTTPS endpoint or credentials; tunnel skipped'
      return
    fi
  fi

  (
    clear_newt_regions
    umask 077
    state_dir="$(mktemp -d "/tmp/andline-newt-${region,,}.XXXXXXXX")" || {
      echo "[newt:$region] failed to create private state directory"
      exit 1
    }
    trap 'rm -rf -- "$state_dir"' EXIT
    export PANGOLIN_ENDPOINT="$endpoint" NEWT_ID="$id" NEWT_SECRET="$secret"
    export CONFIG_FILE="$state_dir/config.json" HEALTH_FILE="$state_dir/healthy"
    export PORT=0 USE_NATIVE_INTERFACE=false USE_NATIVE_MAIN_INTERFACE=false
    export NEWT_METRICS_PROMETHEUS_ENABLED=false NEWT_METRICS_OTLP_ENABLED=false NEWT_PPROF_ENABLED=false
    unset NEWT_PROVISIONING_KEY NEWT_NAME BLUEPRINT_FILE PROVISIONING_BLUEPRINT_FILE
    unset UPDOWN_SCRIPT DOCKER_SOCKET AD_KEY
    if [[ "$region" != RU || "${from_file:-}" == 1 ]]; then
      unset TLS_CLIENT_CERT TLS_CLIENT_KEY TLS_CLIENT_CERT_PKCS12 AD_PRINCIPALS_FILE AD_CA_CERT_PATH
    fi
    echo "[newt:$region] starting independent tunnel"
    newt_supervise "$region"
  ) &
}

start_newt_tunnels() {
  start_newt_primary
  start_newt_region RU
  start_newt_region RU2
  clear_newt_regions
}

# Strict, complete snapshots. A missing file, partial upload or invalid row is
# never a request to stop a tunnel. Never evaluate file contents as shell code.
newt_reconcile() {
  local file="$1" code endpoint id secret extra line from_file=1
  local -A wanted=()
  local -a lines=() ids=("${NEWT_ID:-}" "${NEWT_ID_RU:-}" "${NEWT_ID_RU2:-}")
  local -a secrets=("${NEWT_SECRET:-}" "${NEWT_SECRET_RU:-}" "${NEWT_SECRET_RU2:-}")
  [[ -f "$file" && ! -L "$file" && -O "$file" ]] || return 1
  [[ "$(stat -c %s "$file")" -le 16384 && "$(stat -c %a "$file")" == 600 ]] || return 1
  mapfile -t lines < "$file" || return 1
  (( ${#lines[@]} >= 2 && ${#lines[@]} <= 8 )) || return 1
  [[ ${lines[0]} == ANDLINE-1 && ${lines[-1]} == END ]] || return 1
  for line in "${lines[@]:1:${#lines[@]}-2}"; do
    read -r code endpoint id secret extra <<< "$line"
    [[ "$code" =~ ^[a-z][a-z][2-9]?$ && "$code" != mc && -z "$extra" ]] || return 1
    code="${code^^}"
    [[ -z "${wanted[$code]:-}" && "$endpoint" =~ ^https://[a-zA-Z0-9][a-zA-Z0-9.-]*(:[0-9]{1,5})?/?$ ]] || return 1
    [[ "$id" =~ ^[[:graph:]]{1,512}$ && "$secret" =~ ^[[:graph:]]{1,512}$ ]] || return 1
    case "$code" in
      PL) [[ -z "${NEWT_ID:-}${NEWT_SECRET:-}" ]] || return 1 ;;
      RU) [[ -z "${NEWT_ID_RU:-}${NEWT_SECRET_RU:-}" ]] || return 1 ;;
      RU2) [[ -z "${NEWT_ID_RU2:-}${NEWT_SECRET_RU2:-}" ]] || return 1 ;;
    esac
    local prev
    for prev in "${ids[@]}"; do [[ "$prev" != "$id" ]] || return 1; done
    for prev in "${secrets[@]}"; do [[ "$prev" != "$secret" ]] || return 1; done
    ids+=("$id")
    secrets+=("$secret")
    wanted[$code]="$endpoint $id $secret"
  done
  for code in "${!running[@]}"; do
    if [[ "${running[$code]}" != "${wanted[$code]:-}" ]] || ! kill -0 "${pids[$code]}" 2>/dev/null; then
      kill "${pids[$code]}" 2>/dev/null || true
      wait "${pids[$code]}" 2>/dev/null || true
      unset "running[$code]" "pids[$code]"
      echo "[newt:$code] stopped"
    fi
  done
  for code in "${!wanted[@]}"; do
    [[ -z "${running[$code]:-}" ]] || continue
    read -r endpoint id secret <<< "${wanted[$code]}"
    start_newt_region "$code" "$endpoint" "$id" "$secret"
    pids[$code]=$!
    running[$code]="${wanted[$code]}"
  done
}

watch_newt_routes() {
  local file="$1" invalid=0 before after
  local -A running=() pids=()
  trap 'for pid in "${pids[@]}"; do kill "$pid" 2>/dev/null || true; done; wait || true; exit 0' TERM INT
  while true; do
    # Acknowledge only a stable, validated snapshot after child reconciliation.
    before=''
    if [[ -n "${ANDLINE_NEWT_STATE:-}" && -f "$file" && ! -L "$file" && -O "$file" &&
          "$(stat -c %s "$file")" -le 16384 ]]; then
      before=$(sha256sum 2>/dev/null < "$file") || before=''
    fi
    if newt_reconcile "$file"; then
      invalid=0
      if [[ -n "${ANDLINE_NEWT_STATE:-}" && -n "$before" ]]; then
        after=$(sha256sum 2>/dev/null < "$file") || after=''
        if [[ "$before" == "$after" ]]; then
          printf '%s\n' "${after%% *}" > "$ANDLINE_NEWT_STATE/next" &&
            mv -f "$ANDLINE_NEWT_STATE/next" "$ANDLINE_NEWT_STATE/applied" || true
        fi
      fi
    elif [[ -e "$file" && $invalid == 0 ]]; then
      echo '[newt] invalid routes snapshot or permissions (expected 0600); retaining previous routes'
      invalid=1
    fi
    sleep 5
  done
}
