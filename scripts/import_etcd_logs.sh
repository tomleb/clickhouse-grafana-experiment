#!/usr/bin/env bash

set -euo pipefail

if [[ $# -ne 1 ]]; then
  printf 'Usage: %s <root-directory-containing-controlplane-logs>
' "$0"
  exit 1
fi

ROOT_DIR="$1"

if [[ ! -d "$ROOT_DIR" ]]; then
  printf 'Directory does not exist: %s
' "$ROOT_DIR"
  exit 1
fi

if ! command -v docker >/dev/null 2>&1; then
  printf 'docker is required but was not found in PATH
'
  exit 1
fi

if ! command -v jq >/dev/null 2>&1; then
  printf 'jq is required but was not found in PATH
'
  exit 1
fi

# Find etcd pod log files (namespace kube-system)
# Path example: .../podlogs/kube-system-etcd-Localcp1
mapfile -t LOG_FILES < <(find "$ROOT_DIR" -type f -path '*/podlogs/kube-system-etcd-*' ! -name '*-previous' | sort)

if [[ ${#LOG_FILES[@]} -eq 0 ]]; then
  printf 'No etcd log files found under %s
' "$ROOT_DIR"
  exit 1
fi

printf 'Found %d etcd log files
' "${#LOG_FILES[@]}"

for log_file in "${LOG_FILES[@]}"; do
  filename=$(basename "$log_file")
  
  # Validation: expecting kube-system-etcd-<node>
  if [[ ! "$filename" =~ ^kube-system-etcd-.*$ ]]; then
    continue
  fi

  printf 'Importing %s
' "$log_file"

  # Extract namespace and pod name
  namespace="kube-system"
  pod_name="${filename#kube-system-}"

  # Format logs into JSONEachRow using jq, injecting extracted variables
  # etcd logs are already JSON, but we treat them as raw strings (using -R)
  # to correctly map into the log_line String column in ClickHouse
  cat "$log_file" | jq -R -c --arg ns "$namespace" --arg pod "$pod_name" '{
    namespace: $ns,
    pod_name: $pod,
    log_line: .
  }' | docker compose exec -T clickhouse clickhouse-client \
    --user admin \
    --password admin_password \
    --database audit \
    --query "INSERT INTO etcd_logs_raw FORMAT JSONEachRow"
done

printf 'Import completed.
'
printf 'Run this to verify:
'
printf 'docker compose exec clickhouse clickhouse-client --user admin --password admin_password --database audit --query "SELECT count() FROM etcd_logs"
'
