#!/usr/bin/env bash

set -euo pipefail

if [[ $# -ne 1 ]]; then
  printf 'Usage: %s <root-directory-containing-controlplane-logs>\n' "$0"
  exit 1
fi

ROOT_DIR="$1"

if [[ ! -d "$ROOT_DIR" ]]; then
  printf 'Directory does not exist: %s\n' "$ROOT_DIR"
  exit 1
fi

if ! command -v docker >/dev/null 2>&1; then
  printf 'docker is required but was not found in PATH\n'
  exit 1
fi

mapfile -t LOG_FILES < <(find "$ROOT_DIR" -type f -path '*/rke2/server-logs/audit*.log' | sort)

if [[ ${#LOG_FILES[@]} -eq 0 ]]; then
  printf 'No audit log files found under %s\n' "$ROOT_DIR"
  exit 1
fi

printf 'Found %d audit files\n' "${#LOG_FILES[@]}"

for log_file in "${LOG_FILES[@]}"; do
  printf 'Importing %s\n' "$log_file"
  docker compose exec -T clickhouse clickhouse-client \
    --user admin \
    --password admin_password \
    --database audit \
    --query "INSERT INTO k8s_audit_raw (event_json) FORMAT LineAsString" < "$log_file"
done

printf 'Import completed.\n'
printf 'Run this to verify:\n'
printf 'docker compose exec clickhouse clickhouse-client --user admin --password admin_password --database audit --query "SELECT count() FROM k8s_audit"\n'
