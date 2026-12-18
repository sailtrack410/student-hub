-- MySQL requires an index for fk_jw_binding_user while V32 and V33 replace
-- its backing unique constraint. Keep the checksums of those versions intact.
CREATE INDEX idx_jw_binding_user_v32_bridge ON jw_binding (user_id);
