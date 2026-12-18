ALTER TABLE ai_knowledge_base
    ADD COLUMN assistant_intents VARCHAR(1000) NOT NULL DEFAULT '["GENERAL"]';
