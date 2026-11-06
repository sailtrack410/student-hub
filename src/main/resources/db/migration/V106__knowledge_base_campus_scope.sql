ALTER TABLE ai_knowledge_base ADD COLUMN campus_id BIGINT NULL;
CREATE INDEX idx_kb_campus ON ai_knowledge_base(campus_id);
