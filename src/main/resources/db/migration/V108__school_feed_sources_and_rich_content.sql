-- 学校资讯来源扩展；保留现有来源和管理员配置，不回填/重新发布历史文章。
-- 高教信息含历史文章，按 max_age_days 跳过；教学建设展开直接子栏目。
-- Markdown/附件 URL 与长文块需要超过 MySQL TEXT 的 64 KiB 容量。
ALTER TABLE official_feed_article MODIFY COLUMN content_blocks MEDIUMTEXT NULL;
ALTER TABLE official_feed_article MODIFY COLUMN plain_text MEDIUMTEXT NULL;
ALTER TABLE community_post MODIFY COLUMN content_blocks MEDIUMTEXT NULL;

INSERT INTO official_feed_source
    (id, campus_id, source_name, list_url, section_id, author_id, max_pages, max_articles, max_age_days, enabled,
     created_at, updated_at, created_by, updated_by, deleted, version)
SELECT 8004, 1, '教务处·教学动态', 'https://jwc.mycc.edu.cn/jwgl/jxdt.htm', 6005, 990000000000000002, 1, 3, 365, 1,
       CURRENT_TIMESTAMP, CURRENT_TIMESTAMP, 0, 0, 0, 0
WHERE NOT EXISTS (SELECT 1 FROM official_feed_source WHERE campus_id = 1 AND list_url = 'https://jwc.mycc.edu.cn/jwgl/jxdt.htm' AND deleted = 0);

INSERT INTO official_feed_source
    (id, campus_id, source_name, list_url, section_id, author_id, max_pages, max_articles, max_age_days, enabled,
     created_at, updated_at, created_by, updated_by, deleted, version)
SELECT 8005, 1, '教务处·通知公告', 'https://jwc.mycc.edu.cn/jwgl/tzgg.htm', 6005, 990000000000000002, 1, 3, 365, 1,
       CURRENT_TIMESTAMP, CURRENT_TIMESTAMP, 0, 0, 0, 0
WHERE NOT EXISTS (SELECT 1 FROM official_feed_source WHERE campus_id = 1 AND list_url = 'https://jwc.mycc.edu.cn/jwgl/tzgg.htm' AND deleted = 0);

INSERT INTO official_feed_source
    (id, campus_id, source_name, list_url, section_id, author_id, max_pages, max_articles, max_age_days, enabled,
     created_at, updated_at, created_by, updated_by, deleted, version)
SELECT 8006, 1, '教务处·教学建设', 'https://jwc.mycc.edu.cn/jxjs.htm', 6005, 990000000000000002, 1, 3, 365, 1,
       CURRENT_TIMESTAMP, CURRENT_TIMESTAMP, 0, 0, 0, 0
WHERE NOT EXISTS (SELECT 1 FROM official_feed_source WHERE campus_id = 1 AND list_url = 'https://jwc.mycc.edu.cn/jxjs.htm' AND deleted = 0);

INSERT INTO official_feed_source
    (id, campus_id, source_name, list_url, section_id, author_id, max_pages, max_articles, max_age_days, enabled,
     created_at, updated_at, created_by, updated_by, deleted, version)
SELECT 8007, 1, '教务处·高教信息', 'https://jwc.mycc.edu.cn/gjxx.htm', 6005, 990000000000000002, 1, 3, 365, 1,
       CURRENT_TIMESTAMP, CURRENT_TIMESTAMP, 0, 0, 0, 0
WHERE NOT EXISTS (SELECT 1 FROM official_feed_source WHERE campus_id = 1 AND list_url = 'https://jwc.mycc.edu.cn/gjxx.htm' AND deleted = 0);

INSERT INTO official_feed_source
    (id, campus_id, source_name, list_url, section_id, author_id, max_pages, max_articles, max_age_days, enabled,
     created_at, updated_at, created_by, updated_by, deleted, version)
SELECT 8008, 1, '马克思主义学院·学院新闻', 'https://mksxy.mycc.edu.cn/xyxw.htm', 6005, 990000000000000001, 1, 3, 365, 1,
       CURRENT_TIMESTAMP, CURRENT_TIMESTAMP, 0, 0, 0, 0
WHERE NOT EXISTS (SELECT 1 FROM official_feed_source WHERE campus_id = 1 AND list_url = 'https://mksxy.mycc.edu.cn/xyxw.htm' AND deleted = 0);

INSERT INTO official_feed_source
    (id, campus_id, source_name, list_url, section_id, author_id, max_pages, max_articles, max_age_days, enabled,
     created_at, updated_at, created_by, updated_by, deleted, version)
SELECT 8009, 1, '人工智能学院·学院动态', 'https://xdjsxy.mycc.edu.cn/xwzx/xydt.htm', 6005, 990000000000000001, 1, 3, 365, 1,
       CURRENT_TIMESTAMP, CURRENT_TIMESTAMP, 0, 0, 0, 0
WHERE NOT EXISTS (SELECT 1 FROM official_feed_source WHERE campus_id = 1 AND list_url = 'https://xdjsxy.mycc.edu.cn/xwzx/xydt.htm' AND deleted = 0);

INSERT INTO official_feed_source
    (id, campus_id, source_name, list_url, section_id, author_id, max_pages, max_articles, max_age_days, enabled,
     created_at, updated_at, created_by, updated_by, deleted, version)
SELECT 8010, 1, '智能制造与工程学院·学院动态', 'https://xdcsjsxy.mycc.edu.cn/xydt.htm', 6005, 990000000000000001, 1, 3, 365, 1,
       CURRENT_TIMESTAMP, CURRENT_TIMESTAMP, 0, 0, 0, 0
WHERE NOT EXISTS (SELECT 1 FROM official_feed_source WHERE campus_id = 1 AND list_url = 'https://xdcsjsxy.mycc.edu.cn/xydt.htm' AND deleted = 0);

INSERT INTO official_feed_source
    (id, campus_id, source_name, list_url, section_id, author_id, max_pages, max_articles, max_age_days, enabled,
     created_at, updated_at, created_by, updated_by, deleted, version)
SELECT 8011, 1, '健康与教育学院·新闻动态', 'https://xdfw.mycc.edu.cn/xyzx/xwdt.htm', 6005, 990000000000000001, 1, 3, 365, 1,
       CURRENT_TIMESTAMP, CURRENT_TIMESTAMP, 0, 0, 0, 0
WHERE NOT EXISTS (SELECT 1 FROM official_feed_source WHERE campus_id = 1 AND list_url = 'https://xdfw.mycc.edu.cn/xyzx/xwdt.htm' AND deleted = 0);

INSERT INTO official_feed_source
    (id, campus_id, source_name, list_url, section_id, author_id, max_pages, max_articles, max_age_days, enabled,
     created_at, updated_at, created_by, updated_by, deleted, version)
SELECT 8012, 1, '商学院·学院新闻', 'https://jgxy.mycc.edu.cn/xwdt/xyxw.htm', 6005, 990000000000000001, 1, 3, 365, 1,
       CURRENT_TIMESTAMP, CURRENT_TIMESTAMP, 0, 0, 0, 0
WHERE NOT EXISTS (SELECT 1 FROM official_feed_source WHERE campus_id = 1 AND list_url = 'https://jgxy.mycc.edu.cn/xwdt/xyxw.htm' AND deleted = 0);

INSERT INTO official_feed_source
    (id, campus_id, source_name, list_url, section_id, author_id, max_pages, max_articles, max_age_days, enabled,
     created_at, updated_at, created_by, updated_by, deleted, version)
SELECT 8013, 1, '创意设计学院·学院动态', 'https://cysjxy.mycc.edu.cn/xwdt/xydt.htm', 6005, 990000000000000001, 1, 3, 365, 1,
       CURRENT_TIMESTAMP, CURRENT_TIMESTAMP, 0, 0, 0, 0
WHERE NOT EXISTS (SELECT 1 FROM official_feed_source WHERE campus_id = 1 AND list_url = 'https://cysjxy.mycc.edu.cn/xwdt/xydt.htm' AND deleted = 0);

INSERT INTO official_feed_source
    (id, campus_id, source_name, list_url, section_id, author_id, max_pages, max_articles, max_age_days, enabled,
     created_at, updated_at, created_by, updated_by, deleted, version)
SELECT 8014, 1, '终身教育学院·新闻动态', 'https://jxjy.mycc.edu.cn/xwdt.htm', 6005, 990000000000000001, 1, 3, 365, 1,
       CURRENT_TIMESTAMP, CURRENT_TIMESTAMP, 0, 0, 0, 0
WHERE NOT EXISTS (SELECT 1 FROM official_feed_source WHERE campus_id = 1 AND list_url = 'https://jxjy.mycc.edu.cn/xwdt.htm' AND deleted = 0);

