-- 撤销会逻辑删除记录。保留所有撤销历史，同时限制每名用户每枚勋章只有一条有效记录。
-- 沿用 V98 和 V104 的生成列方案，先建立新约束再移除旧索引。
ALTER TABLE user_achievement_badge ADD COLUMN active_flag TINYINT GENERATED ALWAYS AS (CASE WHEN deleted = 0 THEN 0 END) NULL;
ALTER TABLE user_achievement_badge ADD CONSTRAINT uk_user_badge_active UNIQUE (user_id, badge_code, active_flag);
ALTER TABLE user_achievement_badge DROP INDEX uk_user_badge;
