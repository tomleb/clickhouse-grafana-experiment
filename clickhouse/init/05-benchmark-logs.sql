CREATE TABLE IF NOT EXISTS audit.benchmark_reports_raw
(
    ingested_at DateTime64(3, 'UTC') DEFAULT now64(3),
    suite_description String,
    report_json String CODEC(ZSTD(6))
)
ENGINE = MergeTree
PARTITION BY toYYYYMM(ingested_at)
ORDER BY (ingested_at);

CREATE TABLE IF NOT EXISTS audit.benchmark_reports
(
    ts DateTime64(9, 'UTC'),
    suite_description LowCardinality(String),
    test_name String,
    state LowCardinality(String),
    runtime_ns Int64,
    attempts Int32,
    raw_json String CODEC(ZSTD(6))
)
ENGINE = ReplacingMergeTree
PARTITION BY toYYYYMM(ts)
ORDER BY (ts, suite_description, test_name)
SETTINGS index_granularity = 8192;

CREATE MATERIALIZED VIEW IF NOT EXISTS audit.mv_benchmark_reports_parse
TO audit.benchmark_reports
AS
SELECT
    parseDateTime64BestEffortOrNull(JSON_VALUE(report_json, '$.StartTime')) AS ts,
    suite_description,
    JSON_VALUE(report_json, '$.LeafNodeText') AS test_name,
    JSON_VALUE(report_json, '$.State') AS state,
    toUInt64OrZero(JSON_VALUE(report_json, '$.RunTime')) AS runtime_ns,
    toUInt32OrZero(JSON_VALUE(report_json, '$.NumAttempts')) AS attempts,
    report_json AS raw_json
FROM audit.benchmark_reports_raw
WHERE ts IS NOT NULL;
