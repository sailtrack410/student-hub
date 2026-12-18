-- 版本列表与 MyBatis 逻辑删除均仅使用 deleted=0 的记录。
-- 已删除历史版本不应继续占用平台+渠道+构建号，也不能约束为 deleted=1 仅一条。
-- 沿用 V98 的 MySQL 8 / H2(MySQL模式) 兼容生成列方案：
-- 有效行 active_flag=0，已删除行=NULL；NULL 不参与唯一性冲突，可保留多次删除历史。
-- 先建立新约束再删除旧约束，迁移过程始终保持有效版本唯一。
ALTER TABLE app_version ADD COLUMN active_flag TINYINT GENERATED ALWAYS AS (CASE WHEN deleted = 0 THEN 0 END) NULL;
ALTER TABLE app_version ADD CONSTRAINT uk_app_version_active UNIQUE (platform, channel, version_code, active_flag);
ALTER TABLE app_version DROP INDEX uk_app_version_platform_channel_code;
