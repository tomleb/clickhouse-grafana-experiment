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

if ! command -v jq >/dev/null 2>&1; then
  printf 'jq is required but was not found in PATH\n'
  exit 1
fi

# Find rancher pod log files (excluding webhooks and previous logs)
mapfile -t LOG_FILES < <(find "$ROOT_DIR" -type f -path '*/podlogs/cattle-system-rancher-*' ! -name '*-previous' ! -name '*webhook*' | sort)

if [[ ${#LOG_FILES[@]} -eq 0 ]]; then
  printf 'No pod log files found under %s\n' "$ROOT_DIR"
  exit 1
fi

printf 'Found %d log files\n' "${#LOG_FILES[@]}"

for log_file in "${LOG_FILES[@]}"; do
  filename=$(basename "$log_file")
  
  # Strict validation to ensure we only process logs like cattle-system-rancher-7b7f6c986c-wllb4
  if [[ ! "$filename" =~ ^cattle-system-rancher-[a-z0-9]+-[a-z0-9]+$ ]]; then
    continue
  fi

  printf 'Importing %s\n' "$log_file"

  # Extract namespace and pod name
  namespace="cattle-system"
  pod_name="${filename#cattle-system-}"

  # Extract year from directory path (e.g. Localcp3-2026-02-19_13_54_07)
  # If it fails, default to current year
  year=$(echo "$log_file" | grep -oE '[0-9]{4}-[0-9]{2}-[0-9]{2}' | head -1 | cut -d'-' -f1 || true)
  if [[ -z "$year" ]]; then
    year=$(date +%Y)
  fi

  # Format logs into JSONEachRow using jq, injecting extracted variables
  cat "$log_file" | jq -R -c --arg ns "$namespace" --arg pod "$pod_name" --argjson yr "$year" '{
    log_year: $yr,
    namespace: $ns,
    pod_name: $pod,
    log_line: .
  }' | docker compose exec -T clickhouse clickhouse-client \
    --user admin \
    --password admin_password \
    --database audit \
    --query "INSERT INTO rancher_logs_raw FORMAT JSONEachRow"
done

printf 'Import completed.\n'
printf 'Run this to verify:\n'
printf 'docker compose exec clickhouse clickhouse-client --user admin --password admin_password --database audit --query "SELECT count() FROM rancher_logs"\n'
