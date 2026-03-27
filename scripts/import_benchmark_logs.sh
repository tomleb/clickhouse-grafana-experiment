#!/usr/bin/env bash

set -euo pipefail

if [[ $# -ne 1 ]]; then
  printf 'Usage: %s <benchmark-results-json-file>\n' "$0"
  exit 1
fi

LOG_FILE="$1"

if [[ ! -f "$LOG_FILE" ]]; then
  printf 'File does not exist: %s\n' "$LOG_FILE"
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

printf 'Importing %s\n' "$LOG_FILE"

# Flatten the benchmark JSON and insert into ClickHouse
# We filter for records with non-null ContainerHierarchyTexts
cat "$LOG_FILE" | jq -c '.[] | .SuiteDescription as $sd | .SpecReports[] | select(.ContainerHierarchyTexts != null) | {
  suite_description: $sd,
  report_json: . | tostring
}' | docker compose exec -T clickhouse clickhouse-client \
  --user admin \
  --password admin_password \
  --database audit \
  --query "INSERT INTO benchmark_reports_raw FORMAT JSONEachRow"

printf 'Import completed.\n'
printf 'Run this to verify:\n'
printf 'docker compose exec clickhouse clickhouse-client --user admin --password admin_password --database audit --query "SELECT count() FROM benchmark_reports"\n'
