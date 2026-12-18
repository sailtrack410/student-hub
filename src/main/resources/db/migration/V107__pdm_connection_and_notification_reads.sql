CREATE TABLE pdm_connection (
    user_id BIGINT NOT NULL PRIMARY KEY,
    pdm_user_id VARCHAR(128) NOT NULL,
    revision VARCHAR(36) NOT NULL,
    credential_cipher TEXT NULL,
    profile_json TEXT NOT NULL,
    connection_status VARCHAR(32) NOT NULL,
    connected_at TIMESTAMP NOT NULL,
    last_validated_at TIMESTAMP NOT NULL,
    last_synced_at TIMESTAMP NULL
);

CREATE TABLE pdm_notification_read (
    user_id BIGINT NOT NULL,
    pdm_user_id VARCHAR(128) NOT NULL,
    notification_id VARCHAR(80) NOT NULL,
    read_at TIMESTAMP NOT NULL,
    PRIMARY KEY (user_id, pdm_user_id, notification_id)
);

CREATE TABLE pdm_record_ref (
    user_id BIGINT NOT NULL,
    revision VARCHAR(36) NOT NULL,
    record_id VARCHAR(128) NOT NULL,
    period VARCHAR(8) NOT NULL,
    start_date VARCHAR(32) NULL,
    PRIMARY KEY (user_id, revision, record_id, period)
);
