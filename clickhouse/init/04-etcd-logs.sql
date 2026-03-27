CREATE TABLE IF NOT EXISTS audit.etcd_logs_raw
(
    ingested_at DateTime64(3, 'UTC') DEFAULT now64(3),
    namespace String,
    pod_name String,
    log_line String CODEC(ZSTD(6))
)
ENGINE = MergeTree
PARTITION BY toYYYYMM(ingested_at)
ORDER BY (ingested_at);

CREATE TABLE IF NOT EXISTS audit.etcd_logs
(
    ts DateTime64(6, 'UTC'),
    level LowCardinality(String),
    namespace LowCardinality(String),
    pod_name LowCardinality(String),
    caller String,
    message String CODEC(ZSTD(6)),
    attributes Map(String, String),
    raw_log String CODEC(ZSTD(6)),
    INDEX idx_attributes_keys mapKeys(attributes) TYPE bloom_filter(0.01) GRANULARITY 1,
    INDEX idx_attributes_values mapValues(attributes) TYPE bloom_filter(0.01) GRANULARITY 1
)
ENGINE = ReplacingMergeTree
PARTITION BY toYYYYMM(ts)
ORDER BY (ts, namespace, pod_name, cityHash64(raw_log))
SETTINGS index_granularity = 8192;

CREATE MATERIALIZED VIEW IF NOT EXISTS audit.mv_etcd_logs_parse
TO audit.etcd_logs
AS
SELECT
    parseDateTime64BestEffortOrNull(JSONExtractString(log_line, 'ts'), 6, 'UTC') AS ts,
    upper(JSONExtractString(log_line, 'level')) AS level,
    namespace,
    pod_name,
    JSONExtractString(log_line, 'caller') AS caller,
    JSONExtractString(log_line, 'msg') AS message,
    JSONExtract(log_line, 'Map(String, String)') AS attributes,
    log_line AS raw_log
FROM audit.etcd_logs_raw
WHERE ts IS NOT NULL;
