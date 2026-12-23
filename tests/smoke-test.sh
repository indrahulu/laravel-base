#!/usr/bin/env bash
set -Eeuo pipefail

COMPOSE_FILE="${COMPOSE_FILE:-tests/docker-compose-smoke.yml}"
PROJECT_NAME="${PROJECT_NAME:-laravel-base-smoke}"

WEB_HTTP_PORT="${WEB_HTTP_PORT:-18080}"
WEB_HTTPS_PORT="${WEB_HTTPS_PORT:-18443}"
ALL_HTTP_PORT="${ALL_HTTP_PORT:-28080}"
ALL_HTTPS_PORT="${ALL_HTTPS_PORT:-28443}"

log() {
  printf '[smoke-test] %s\n' "$*"
}

run_compose() {
  docker compose -p "${PROJECT_NAME}" -f "${COMPOSE_FILE}" "$@"
}

cleanup() {
  log "dumping container logs for diagnostics"
  for service in web web-upload-override web-health-optional all-health-optional web-health-root web-health-failing all-health-failing worker scheduler all all-no-queue timezone boot-hooks storage-link-writable storage-link-readonly redis; do
    log "--- logs: ${service} ---"
    run_compose logs --tail=50 "${service}" 2>&1 || true
  done

  log "tearing down stack"
  run_compose --profile checks down -v --remove-orphans >/dev/null 2>&1 || true
}

assert_http() {
  local url="$1"
  curl --fail --silent --show-error --insecure "${url}" >/dev/null
}

assert_running() {
  local service="$1"
  local cid

  cid="$(run_compose ps -q "${service}")"
  if [[ -z "${cid}" ]]; then
    log "service ${service} has no container id"
    return 1
  fi

  local state
  state="$(docker inspect -f '{{.State.Status}}' "${cid}")"
  [[ "${state}" == "running" ]]
}

assert_healthy_or_running() {
  local service="$1"
  local cid

  cid="$(run_compose ps -q "${service}")"
  if [[ -z "${cid}" ]]; then
    log "service ${service} has no container id"
    return 1
  fi

  local health
  health="$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' "${cid}")"
  [[ "${health}" == "healthy" || "${health}" == "none" ]]
}

assert_health_status() {
  local service="$1"
  local expected="$2"
  local cid health

  cid="$(run_compose ps -q "${service}")"
  if [[ -z "${cid}" ]]; then
    log "service ${service} has no container id"
    return 1
  fi

  health="$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' "${cid}")"
  if [[ "${health}" != "${expected}" ]]; then
    log "unexpected health status in ${service}: expected=${expected} actual=${health}"
    return 1
  fi
}

assert_process_running() {
  local service="$1"
  local process_pattern="$2"
  local cid

  cid="$(run_compose ps -q "${service}")"
  if [[ -z "${cid}" ]]; then
    log "service ${service} has no container id"
    return 1
  fi

  docker exec "${cid}" pgrep -f "${process_pattern}" >/dev/null 2>&1
}

assert_queue_worker_count() {
  local service="$1"
  local expected="$2"
  local cid count

  cid="$(run_compose ps -q "${service}")"
  if [[ -z "${cid}" ]]; then
    log "service ${service} has no container id"
    return 1
  fi

  count="$(docker exec "${cid}" sh -c "pgrep -af 'php.*artisan [q]ueue:work' | wc -l")"
  if [[ "${count}" -ne "${expected}" ]]; then
    log "unexpected queue worker count in ${service}: expected=${expected} actual=${count}"
    return 1
  fi
}

assert_php_version() {
  local service="$1"
  local expected="$2"
  local cid actual

  cid="$(run_compose ps -q "${service}")"
  if [[ -z "${cid}" ]]; then
    log "service ${service} has no container id"
    return 1
  fi

  actual="$(docker exec "${cid}" php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')"
  if [[ "${actual}" != "${expected}" ]]; then
    log "PHP version mismatch in ${service}: expected=${expected} actual=${actual}"
    return 1
  fi
}

assert_timezone() {
  local service="$1"
  local expected="$2"
  local cid php_timezone os_timezone

  cid="$(run_compose ps -q "${service}")"
  if [[ -z "${cid}" ]]; then
    log "service ${service} has no container id"
    return 1
  fi

  php_timezone="$(docker exec "${cid}" php -r 'echo date_default_timezone_get();')"
  os_timezone="$(MSYS_NO_PATHCONV=1 docker exec "${cid}" cat /etc/timezone)"
  [[ "${php_timezone}" == "${expected}" && "${os_timezone}" == "${expected}" ]]
}

assert_php_upload_limits() {
  local service="$1"
  local expected_upload="$2"
  local expected_post="$3"
  local cid actual_upload actual_post

  cid="$(run_compose ps -q "${service}")"
  if [[ -z "${cid}" ]]; then
    log "service ${service} has no container id"
    return 1
  fi

  read -r actual_upload actual_post < <(
    docker exec "${cid}" php -r 'echo ini_get("upload_max_filesize")." ".ini_get("post_max_size");'
  )
  if [[ "${actual_upload}" != "${expected_upload}" || "${actual_post}" != "${expected_post}" ]]; then
    log "unexpected PHP upload limits in ${service}: expected=${expected_upload}/${expected_post} actual=${actual_upload}/${actual_post}"
    return 1
  fi
}

assert_nginx_body_limit() {
  local service="$1"
  local expected="$2"
  local cid

  cid="$(run_compose ps -q "${service}")"
  if [[ -z "${cid}" ]]; then
    log "service ${service} has no container id"
    return 1
  fi

  if ! docker exec "${cid}" grep -Fq "client_max_body_size ${expected};" /etc/nginx/conf.d/default.conf; then
    log "unexpected Nginx body limit in ${service}: expected=${expected}"
    return 1
  fi
}

assert_startup_rejected() {
  local description="$1"
  local expected_message="$2"
  shift 2

  local output
  if output="$(docker run --rm "$@" "${IMAGE}" 2>&1)"; then
    log "${description} unexpectedly started"
    return 1
  fi

  if [[ "${output}" != *"${expected_message}"* ]]; then
    log "${description} failed with unexpected output: ${output}"
    return 1
  fi
}

wait_for() {
  local description="$1"
  local command="$2"
  local attempts="${3:-30}"
  local sleep_seconds="${4:-2}"

  local i
  for ((i = 1; i <= attempts; i++)); do
    if eval "${command}"; then
      return 0
    fi
    sleep "${sleep_seconds}"
  done

  log "timed out waiting for ${description}"
  return 1
}

main() {
  trap cleanup EXIT

  log "IMAGE=${IMAGE}"
  log "EXPECTED_PHP_VERSION=${EXPECTED_PHP_VERSION:-<not set>}"
  log "WEB_HTTP_PORT=${WEB_HTTP_PORT} WEB_HTTPS_PORT=${WEB_HTTPS_PORT}"
  log "ALL_HTTP_PORT=${ALL_HTTP_PORT} ALL_HTTPS_PORT=${ALL_HTTPS_PORT}"

  log "starting smoke stack"
  run_compose up -d

  for service in web web-upload-override web-health-optional all-health-optional web-health-root worker scheduler all all-no-queue; do
    wait_for "${service} running" "assert_running ${service}"
    wait_for "${service} healthy" "assert_healthy_or_running ${service}"
  done

  wait_for "web-health-failing running" "assert_running web-health-failing"
  wait_for "web-health-failing unhealthy" "assert_health_status web-health-failing unhealthy"
  wait_for "all-health-failing running" "assert_running all-health-failing"
  wait_for "all-health-failing unhealthy" "assert_health_status all-health-failing unhealthy"

  if [[ -n "${EXPECTED_PHP_VERSION:-}" ]]; then
    log "checking PHP version (expected: ${EXPECTED_PHP_VERSION})"
    wait_for "web PHP version" "assert_php_version web ${EXPECTED_PHP_VERSION}"
    wait_for "all PHP version" "assert_php_version all ${EXPECTED_PHP_VERSION}"
  else
    log "EXPECTED_PHP_VERSION not set, skipping PHP version check"
  fi

  log "checking timezones"
  for service in web worker scheduler all; do
    wait_for "${service} default timezone" "assert_timezone ${service} Asia/Jakarta"
  done
  run_compose --profile checks up -d timezone
  wait_for "timezone running" "assert_running timezone"
  wait_for "override timezone" "assert_timezone timezone Etc/UTC"

  log "checking boot hook file ownership"
  run_compose --profile checks up -d boot-hooks
  wait_for "boot hooks running" "assert_running boot-hooks"
  local boot_cid
  boot_cid="$(run_compose ps -q boot-hooks)"
  docker exec "${boot_cid}" sh -c 'test "$(stat -c %u /var/www/html/storage/boot-hook-test)" = "$(id -u www-data)"'
  docker exec --user www-data "${boot_cid}" test -w /var/www/html/storage/boot-hook-test

  log "checking storage link permissions"
  run_compose --profile checks up -d storage-link-writable storage-link-readonly
  wait_for "writable storage link container" "assert_running storage-link-writable"
  wait_for "unwritable storage link container" "assert_running storage-link-readonly"
  local writable_cid readonly_cid
  writable_cid="$(run_compose ps -q storage-link-writable)"
  readonly_cid="$(run_compose ps -q storage-link-readonly)"
  docker exec "${writable_cid}" test -L /var/www/html/public/storage
  docker exec "${readonly_cid}" test ! -e /var/www/html/public/storage
  run_compose logs --no-color storage-link-readonly | grep -Fq 'WARNING: check that www-data can write to the configured link directories'

  log "checking invalid configuration"
  assert_startup_rejected "invalid APP_ROLE" "APP_ROLE must be one of" -e APP_ROLE=invalid
  assert_startup_rejected "invalid boolean" "PHP_OPCACHE_ENABLE must be true or false" -e PHP_OPCACHE_ENABLE=invalid
  assert_startup_rejected "invalid app path" "APP_ROOT must be an absolute path" -e APP_ROOT=relative
  assert_startup_rejected "invalid health path" "APP_HEALTHCHECK_PATH must be an absolute path" -e APP_HEALTHCHECK_PATH=relative
  assert_startup_rejected "invalid UID" "APP_UID must be numeric" -e APP_UID=invalid
  assert_startup_rejected "invalid GID" "APP_GID must be numeric" -e APP_GID=invalid
  assert_startup_rejected "invalid PHP-FPM value" "PHP_FPM_PM_MAX_CHILDREN must be numeric" -e PHP_FPM_PM_MAX_CHILDREN=invalid
  assert_startup_rejected "invalid queue value" "QUEUE_SLEEP must be numeric" -e QUEUE_SLEEP=invalid
  assert_startup_rejected "invalid timezone" "TZ must be a valid IANA timezone" -e TZ=Mars/Olympus

  log "checking health paths"
  wait_for "optional web HTTP health path" "assert_health_status web-health-optional healthy"
  wait_for "optional all HTTP health path" "assert_health_status all-health-optional healthy"
  wait_for "explicit root health path" "assert_health_status web-health-root healthy"

  log "checking upload limits"
  for service in web all; do
    wait_for "${service} PHP upload limits" "assert_php_upload_limits ${service} 500G 501G"
    wait_for "${service} Nginx default body limit" "assert_nginx_body_limit ${service} 5m"
  done
  wait_for "Nginx body limit override" "assert_nginx_body_limit web-upload-override 500g"

  log "checking worker queue process"
  wait_for "worker process" "assert_process_running worker 'queue:work'"
  wait_for "worker has one queue process" "assert_queue_worker_count worker 1"
  wait_for "all has one queue process" "assert_queue_worker_count all 1"
  wait_for "all without queue process" "assert_queue_worker_count all-no-queue 0"

  log "checking scheduler process"
  wait_for "scheduler process" "assert_process_running scheduler 'schedule:work'"

  log "checking HTTP endpoints"
  wait_for "web HTTP endpoint"  "assert_http http://127.0.0.1:${WEB_HTTP_PORT}/up"
  wait_for "all HTTP endpoint"  "assert_http http://127.0.0.1:${ALL_HTTP_PORT}/up"

  log "checking HTTPS endpoints"
  wait_for "web HTTPS endpoint" "assert_http https://127.0.0.1:${WEB_HTTPS_PORT}/up"
  wait_for "all HTTPS endpoint" "assert_http https://127.0.0.1:${ALL_HTTPS_PORT}/up"

  log "smoke test PASSED"
}

main "$@"
