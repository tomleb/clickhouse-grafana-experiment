# audit-to-graph

Batch ingest Kubernetes audit logs (and other) into ClickHouse and visualize them in Grafana.

This repository is set up for static files (no live tailing).

## What gets deployed

- ClickHouse (storage + SQL analytics)
- Grafana (pre-provisioned with ClickHouse datasource)
- Grafana ClickHouse plugin installed automatically on startup
- Provisioned starter dashboard: `Kubernetes Audit Overview`

## Prerequisites

- Docker + Docker Compose
- Audit logs available on the host filesystem

## Start the stack

```bash
docker compose up -d
```

After startup:

- Grafana: <http://localhost:3000> (`admin` / `admin`)
- ClickHouse HTTP: `localhost:8123`
- ClickHouse native: `localhost:9000`

## Ingest static audit files

Use the one-shot import script. Point it at a root directory containing your control plane captures.

```bash
./scripts/import_audit_logs.sh /path/to/log-root
```

The script discovers files matching:

- `*/rke2/server-logs/audit*.log`

and imports each line as one raw JSON event.

## Database objects

- Raw landing table: `audit.k8s_audit_raw`
- Parsed analytics table: `audit.k8s_audit`
- Parse materialized view: `audit.mv_k8s_audit_parse`

Schema is in:

- `clickhouse/init/02-schema.sql`

## Quick verification queries

Total parsed rows:

```bash
docker compose exec clickhouse clickhouse-client \
  --user admin --password admin_password --database audit \
  --query "SELECT count() FROM k8s_audit"
```

Time range ingested:

```bash
docker compose exec clickhouse clickhouse-client \
  --user admin --password admin_password --database audit \
  --query "SELECT min(ts), max(ts) FROM k8s_audit"
```

Failed `get` requests for `leases` in 1h buckets:

```sql
SELECT
  toStartOfHour(ts) AS hour,
  count() AS failed_get_leases
FROM audit.k8s_audit
WHERE verb = 'get'
  AND resource = 'leases'
  AND status_code != 200
GROUP BY hour
ORDER BY hour;
```

## Grafana notes

- Datasource is provisioned as `ClickHouse` with UID `clickhouse`
- Dashboard provider auto-loads JSON files from `grafana/dashboards`
- Starter dashboard file: `grafana/dashboards/k8s-audit-overview.json`

## Credentials (dev defaults)

- ClickHouse admin: `admin` / `admin_password`
- ClickHouse read-only Grafana user: `grafana_ro` / `grafana_ro_password`
- Grafana admin: `admin` / `admin`

Change these defaults before using outside local/dev environments.
