-- V33 restored the unique user index. V98 also creates its replacement first.
ALTER TABLE jw_binding DROP INDEX idx_jw_binding_user_v32_bridge;
