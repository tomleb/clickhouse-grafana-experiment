CREATE USER IF NOT EXISTS grafana_ro
IDENTIFIED WITH plaintext_password BY 'grafana_ro_password';

GRANT SELECT ON audit.* TO grafana_ro;
