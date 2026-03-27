CREATE DATABASE IF NOT EXISTS audit;

CREATE TABLE IF NOT EXISTS audit.k8s_audit_raw
(
    ingested_at DateTime64(3, 'UTC') DEFAULT now64(3),
    event_json String CODEC(ZSTD(6))
)
ENGINE = MergeTree
PARTITION BY toYYYYMM(ingested_at)
ORDER BY (ingested_at);

CREATE TABLE IF NOT EXISTS audit.k8s_audit
(
    ts DateTime64(3, 'UTC'),
    audit_id UUID,
    stage LowCardinality(String),
    verb LowCardinality(String),
    request_uri String,

    api_group LowCardinality(Nullable(String)),
    api_version LowCardinality(Nullable(String)),
    resource LowCardinality(Nullable(String)),
    namespace LowCardinality(Nullable(String)),
    object_name Nullable(String),

    status_code UInt16,
    decision LowCardinality(Nullable(String)),
    rbac_reason Nullable(String),

    user_name String,
    user_uid Nullable(UUID),
    user_agent String,

    source_ip Nullable(IPv6),
    node_name LowCardinality(Nullable(String)),
    node_uid Nullable(UUID),
    pod_name LowCardinality(Nullable(String)),
    pod_uid Nullable(UUID),

    raw_json String CODEC(ZSTD(6)),

    INDEX idx_resource resource TYPE set(200) GRANULARITY 1,
    INDEX idx_status status_code TYPE minmax GRANULARITY 1,
    INDEX idx_pod pod_name TYPE bloom_filter(0.01) GRANULARITY 64
)
ENGINE = MergeTree
PARTITION BY toYYYYMM(ts)
ORDER BY (ts, ifNull(resource, ''), status_code, ifNull(pod_name, ''), user_name, audit_id)
SETTINGS index_granularity = 8192;

CREATE MATERIALIZED VIEW IF NOT EXISTS audit.mv_k8s_audit_parse
TO audit.k8s_audit
AS
SELECT
    ts,
    toUUIDOrZero(JSON_VALUE(event_json, '$.auditID')) AS audit_id,
    coalesce(nullIf(JSON_VALUE(event_json, '$.stage'), ''), 'Unknown') AS stage,
    coalesce(nullIf(JSON_VALUE(event_json, '$.verb'), ''), 'unknown') AS verb,
    coalesce(JSON_VALUE(event_json, '$.requestURI'), '') AS request_uri,

    nullIf(JSON_VALUE(event_json, '$.objectRef.apiGroup'), '') AS api_group,
    nullIf(JSON_VALUE(event_json, '$.objectRef.apiVersion'), '') AS api_version,
    nullIf(JSON_VALUE(event_json, '$.objectRef.resource'), '') AS resource,
    nullIf(JSON_VALUE(event_json, '$.objectRef.namespace'), '') AS namespace,
    nullIf(JSON_VALUE(event_json, '$.objectRef.name'), '') AS object_name,

    toUInt16OrZero(JSON_VALUE(event_json, '$.responseStatus.code')) AS status_code,
    nullIf(JSON_VALUE(event_json, '$.annotations."authorization.k8s.io/decision"'), '') AS decision,
    nullIf(JSON_VALUE(event_json, '$.annotations."authorization.k8s.io/reason"'), '') AS rbac_reason,

    coalesce(JSON_VALUE(event_json, '$.user.username'), '') AS user_name,
    toUUIDOrNull(JSON_VALUE(event_json, '$.user.uid')) AS user_uid,
    coalesce(JSON_VALUE(event_json, '$.userAgent'), '') AS user_agent,

    toIPv6OrNull(JSON_VALUE(event_json, '$.sourceIPs[0]')) AS source_ip,
    nullIf(JSON_VALUE(event_json, '$.user.extra."authentication.kubernetes.io/node-name"[0]'), '') AS node_name,
    toUUIDOrNull(JSON_VALUE(event_json, '$.user.extra."authentication.kubernetes.io/node-uid"[0]')) AS node_uid,
    nullIf(JSON_VALUE(event_json, '$.user.extra."authentication.kubernetes.io/pod-name"[0]'), '') AS pod_name,
    toUUIDOrNull(JSON_VALUE(event_json, '$.user.extra."authentication.kubernetes.io/pod-uid"[0]')) AS pod_uid,

    event_json AS raw_json
FROM
(
    SELECT
        event_json,
        coalesce(
            parseDateTime64BestEffortOrNull(JSON_VALUE(event_json, '$.stageTimestamp')),
            parseDateTime64BestEffortOrNull(JSON_VALUE(event_json, '$.requestReceivedTimestamp'))
        ) AS ts
    FROM audit.k8s_audit_raw
)
WHERE ts IS NOT NULL;
