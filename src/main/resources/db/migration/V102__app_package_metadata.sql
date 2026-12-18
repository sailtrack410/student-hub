-- APK 内真实元数据；历史包保留 NULL，不根据表单伪造解析结果。
ALTER TABLE app_version ADD COLUMN package_name VARCHAR(255) NULL;
ALTER TABLE app_version ADD COLUMN package_version_code INT NULL;
ALTER TABLE app_version ADD COLUMN package_version_name VARCHAR(255) NULL;
ALTER TABLE app_version ADD COLUMN package_signer_sha256 VARCHAR(1024) NULL;
