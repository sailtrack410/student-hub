CREATE TABLE app_announcement_read (
    user_id BIGINT NOT NULL,
    notice_id BIGINT NOT NULL,
    read_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (user_id, notice_id)
);
CREATE TABLE ai_todo (
    id BIGINT NOT NULL PRIMARY KEY,
    user_id BIGINT NOT NULL,
    message_id BIGINT NOT NULL,
    action_index INT NOT NULL,
    title VARCHAR(200) NOT NULL,
    action_json TEXT NOT NULL,
    state VARCHAR(16) NOT NULL DEFAULT 'OPEN',
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    completed_at TIMESTAMP NULL,
    CONSTRAINT uk_ai_todo_action UNIQUE (user_id, message_id, action_index)
);
CREATE INDEX idx_ai_todo_user_state ON ai_todo(user_id, state);
