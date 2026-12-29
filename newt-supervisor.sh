#!/bin/bash
# Newt supervisors are independent of each other and of the Java process.
newt_supervise() {
  local region="$1"
  while true; do
    /usr/local/bin/newt || true
    printf '[newt:%s] exited, restarting in 5s\n' "$region"
    sleep 5
  done
}

start_newt_primary() {
  if [[ -z "${NEWT_ID:-}" || -z "${NEWT_SECRET:-}" || -z "${PANGOLIN_ENDPOINT:-}" ]]; then
    echo '[newt:primary] skipped (set NEWT_ID, NEWT_SECRET, PANGOLIN_ENDPOINT)'
    return
  fi
  # Preserve the existing endpoint, credentials and Newt config resolution.
  echo '[newt:primary] starting existing tunnel'
  (newt_supervise primary) &
}

start_newt_ru() {
  local endpoint="${PANGOLIN_ENDPOINT_RU:-}"
  local id="${NEWT_ID_RU:-}"
  local secret="${NEWT_SECRET_RU:-}"

  if [[ -z "$endpoint" && -z "$id" && -z "$secret" ]]; then
    echo '[newt:RU] disabled'
    return
  fi
  if [[ -z "$endpoint" || -z "$id" || -z "$secret" ]]; then
    echo '[newt:RU] incomplete credentials; tunnel skipped'
    return
  fi
  local primary_endpoint="${PANGOLIN_ENDPOINT:-}"
  if [[ "${endpoint%/}" == "${primary_endpoint%/}" && "$id" == "${NEWT_ID:-}" ]]; then
    echo '[newt:RU] duplicate primary site; tunnel skipped'
    return
  fi

  (
    # Newt 1.16 resolves CONFIG_FILE before defaults; RU must never read
    # or overwrite the legacy primary config or share a health file.
    umask 077
    state_dir="$(mktemp -d /tmp/andline-newt-ru.XXXXXXXX)" || {
      echo '[newt:RU] failed to create private state directory'
      exit 1
    }
    trap 'rm -rf -- "$state_dir"' EXIT
    export PANGOLIN_ENDPOINT="$endpoint" NEWT_ID="$id" NEWT_SECRET="$secret"
    export CONFIG_FILE="$state_dir/config.json" HEALTH_FILE="$state_dir/healthy"
    # Separate operating-system UDP sockets; no native interface or
    # Prometheus listener competing with the existing primary instance.
    export PORT=0 USE_NATIVE_INTERFACE=false USE_NATIVE_MAIN_INTERFACE=false
    export NEWT_METRICS_PROMETHEUS_ENABLED=false NEWT_METRICS_OTLP_ENABLED=false
    unset NEWT_PROVISIONING_KEY NEWT_NAME BLUEPRINT_FILE PROVISIONING_BLUEPRINT_FILE
    unset UPDOWN_SCRIPT DOCKER_SOCKET AD_KEY
    echo '[newt:RU] starting independent tunnel'
    newt_supervise RU
  ) &
}
