CREATE TABLE IF NOT EXISTS audit.rancher_logs_raw
(
    ingested_at DateTime64(3, 'UTC') DEFAULT now64(3),
    log_year UInt16,
    namespace String,
    pod_name String,
    log_line String CODEC(ZSTD(6))
)
ENGINE = MergeTree
PARTITION BY toYYYYMM(ingested_at)
ORDER BY (ingested_at);

CREATE TABLE IF NOT EXISTS audit.rancher_logs
(
    ts DateTime64(6, 'UTC'),
    level LowCardinality(String),
    namespace LowCardinality(String),
    pod_name LowCardinality(String),
    log_message String CODEC(ZSTD(6)),
    raw_log String CODEC(ZSTD(6))
)
ENGINE = ReplacingMergeTree
PARTITION BY toYYYYMM(ts)
ORDER BY (ts, namespace, pod_name, cityHash64(raw_log))
SETTINGS index_granularity = 8192;

CREATE MATERIALIZED VIEW IF NOT EXISTS audit.mv_rancher_logs_parse
TO audit.rancher_logs
AS
WITH
    -- Try to match logrus format: "2026/02/19 13:53:55 [INFO] msg"
    extractGroups(log_line, '^(\d{4}/\d{2}/\d{2} \d{2}:\d{2}:\d{2})\s+\[([A-Z]+)\]\s+(.*)') AS logrus_match,
    -- Try to match klog format: "I0219 13:54:08.751409      44 handler.go:288] msg"
    extractGroups(log_line, '^([IWEF])(\d{2})(\d{2})\s+(\d{2}:\d{2}:\d{2}\.\d+)\s+(.*)') AS klog_match,
    
    length(logrus_match) > 0 AS is_logrus,
    length(klog_match) > 0 AS is_klog,
    
    -- Construct timestamp string based on which matched
    -- Note: klog doesn't include the year, so we use the log_year extracted by the bash script
    (is_logrus ? logrus_match[1] : (is_klog ? (toString(log_year) || '/' || klog_match[2] || '/' || klog_match[3] || ' ' || klog_match[4]) : '')) AS ts_str,
    
    (is_logrus ? logrus_match[2] : (is_klog ? klog_match[1] : '')) AS raw_level,
    
    -- Normalize severity levels
    multiIf(
        raw_level = 'I', 'INFO',
        raw_level = 'W', 'WARNING',
        raw_level = 'E', 'ERROR',
        raw_level = 'F', 'FATAL',
        raw_level != '', raw_level,
        'UNKNOWN'
    ) AS level,
    
    (is_logrus ? logrus_match[3] : (is_klog ? klog_match[5] : '')) AS log_message
SELECT
    parseDateTime64BestEffortOrNull(ts_str, 6, 'UTC') AS ts,
    level,
    namespace,
    pod_name,
    log_message,
    log_line AS raw_log
FROM audit.rancher_logs_raw
WHERE ts IS NOT NULL; -- This drops lines without a valid timestamp (e.g., git logs)
