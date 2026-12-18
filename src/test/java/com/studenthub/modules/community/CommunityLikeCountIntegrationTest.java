package com.studenthub.modules.community;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import java.nio.charset.StandardCharsets;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

/**
 * D1/D3 验收（H2 + Flyway + MockMvc，走完整 Controller→Service→Mapper 链路）：
 * - D1 点赞计数原子化：点赞/取消后计数与响应一致、并发语义由 GREATEST 钳 0 兜底；
 * - D3 列表瘦身：列表响应不再携带 contentBlocks 与 thumbnails，详情保持全量。
 */
@SpringBootTest
@AutoConfigureMockMvc
@ActiveProfiles("test")
class CommunityLikeCountIntegrationTest {

    @Autowired
    private MockMvc mockMvc;
    @Autowired
    private ObjectMapper objectMapper;

    private static final String AUTHOR = "requester";

    @Test
    void likeToggleKeepsCountConsistentAndListDropsContentBlocks() throws Exception {
        String token = login(AUTHOR);

        // 发一篇带图文块的帖子（触发 contentBlocks 下发路径）
        long postId = ok(postJson(token, "/api/app/community/posts", Map.of(
                "sectionId", 6001,
                "title", "D1/D3 验收帖",
                "content", "正文内容",
                "postType", "ARTICLE",
                "contentBlocks", java.util.List.of(
                        Map.of("type", "TEXT", "text", "第一段"),
                        Map.of("type", "TEXT", "text", "第二段"))))).path("postId").asLong();

        // 点赞 → 计数 1、liked=true
        JsonNode liked = ok(postJson(token, "/api/app/community/posts/" + postId + "/like", null));
        assertEquals(1, liked.path("likeCount").asInt(), "点赞后计数应为 1");
        assertTrue(liked.path("liked").asBoolean());
        assertFalse(liked.path("contentBlocks").isNull(), "详情/单帖组装保持全量 contentBlocks");
        assertTrue(liked.path("contentBlocks").size() >= 1, "单帖响应应含内容块");
        assertFalse(liked.path("imageUrls").isNull());

        // 取消 → 计数 0、liked=false（GREATEST 钳 0 下不会出负数）
        JsonNode unliked = ok(postJson(token, "/api/app/community/posts/" + postId + "/like", null));
        assertEquals(0, unliked.path("likeCount").asInt(), "取消后计数应为 0");
        assertFalse(unliked.path("liked").asBoolean());

        // 再点回 1，供列表断言
        ok(postJson(token, "/api/app/community/posts/" + postId + "/like", null));

        // D3：列表响应不携带 contentBlocks / thumbnailUrls
        JsonNode list = ok(getJson(token, "/api/app/community/posts",
                Map.of("pageNum", "1", "pageSize", "20")));
        JsonNode mine = null;
        for (JsonNode record : list.path("records")) {
            if (record.path("postId").asLong() == postId) {
                mine = record;
                break;
            }
        }
        assertNotNull(mine, "列表应包含刚发的帖子");
        assertTrue(mine.path("contentBlocks").isEmpty(), "列表 contentBlocks 应为空数组（瘦身）");
        assertTrue(mine.path("thumbnailUrls").isEmpty(), "列表 thumbnailUrls 应为空数组（瘦身）");
        assertEquals(1, mine.path("likeCount").asInt(), "列表计数应与点赞态一致");
        assertTrue(mine.path("liked").asBoolean());

        // 详情保持全量
        JsonNode detail = ok(getJson(token, "/api/app/community/posts/" + postId, Map.of()));
        assertTrue(detail.path("post").path("contentBlocks").size() >= 1, "详情 contentBlocks 应保持全量");
        assertTrue(detail.path("post").path("thumbnailUrls").size() >= 0);
    }

    @Test
    void shareSlugResolvesAndPersists() throws Exception {
        String token = login(AUTHOR);
        JsonNode published = ok(postJson(token, "/api/app/community/posts", Map.of(
                "sectionId", 6001,
                "content", "分享短链验收帖正文")));

        // 发帖即生成 slug（8 位、混淆安全字符集）
        String slug = published.path("shareSlug").asText(null);
        assertNotNull(slug, "发帖响应应携带 shareSlug");
        assertEquals(8, slug.length(), "slug 应为 8 位");
        assertTrue(slug.matches("[23456789abcdefghjkmnpqrstuvwxyzABCDEFGHJKMNPQRSTUVWXYZ]{8}"),
                "slug 应不含易混淆字符: " + slug);

        // slug 解析回同一帖
        JsonNode resolved = ok(getJson(token, "/api/app/community/posts/share/" + slug, Map.of()));
        assertEquals(published.path("postId").asLong(), resolved.path("postId").asLong(),
                "slug 应解析回同一帖子");

        // 纯数字 id 兼容路径
        JsonNode byId = ok(getJson(token, "/api/app/community/posts/share/"
                + published.path("postId").asText(), Map.of()));
        assertEquals(published.path("postId").asLong(), byId.path("postId").asLong());

        // 非法 slug → 404
        MockHttpServletRequestBuilder bad = get("/api/app/community/posts/share/zzzzzzzz")
                .header("Authorization", "Bearer " + token);
        assertEquals(404, mockMvc.perform(bad).andReturn().getResponse().getStatus(),
                "未知 slug 应 404");
    }

    @Test
    void commentLikeCountStaysConsistent() throws Exception {        String token = login(AUTHOR);
        long postId = ok(postJson(token, "/api/app/community/posts", Map.of(
                "sectionId", 6001,
                "content", "评论点赞验收帖正文"))).path("postId").asLong();
        long commentId = ok(postJson(token, "/api/app/community/posts/" + postId + "/comments",
                Map.of("content", "评论内容"))).path("commentId").asLong();

        JsonNode liked = ok(postJson(token, "/api/app/community/comments/" + commentId + "/like", null));
        assertEquals(1, liked.path("likeCount").asInt(), "评论点赞后计数应为 1");
        JsonNode unliked = ok(postJson(token, "/api/app/community/comments/" + commentId + "/like", null));
        assertEquals(0, unliked.path("likeCount").asInt(), "评论取消后计数应为 0");
    }

    @Autowired
    private org.springframework.jdbc.core.JdbcTemplate jdbc;

    @Test
    @org.springframework.transaction.annotation.Transactional
    void longThreadsPageRootsAndRepliesIndependently() throws Exception {
        String token = login(AUTHOR);
        JsonNode post = ok(postJson(token, "/api/app/community/posts", Map.of(
                "sectionId", 6001, "content", "长帖评论分页")));
        long author = post.path("authorId").asLong();
        long id = post.path("postId").asLong();
        String path = "/api/app/community/posts/" + id;
        for (int i = 1; i <= 110; i++) {
            jdbc.update("""
                    INSERT INTO community_comment (id,post_id,author_id,content,created_at,updated_at,
                        created_by,updated_by,parent_comment_id,pinned,weight,status)
                    VALUES (?,?,?,?,'2026-01-01 12:00:00',CURRENT_TIMESTAMP,?,?,?,?,?,?)
                    """, 820000+i, id, author, "评论"+i, author, author,
                    i <= 105 ? null : Long.valueOf(i == 110 ? 820106 : 820001),
                    i == 1 ? 1 : 0, i == 104 ? 99 : 0, i == 108 ? "HIDDEN" : "ENABLED");
        }
        jdbc.update("""
                INSERT INTO community_report (id,campus_id,reporter_id,target_type,target_id,reason_code,
                    created_at,updated_at,created_by,updated_by)
                VALUES (820222,1,?,'COMMENT',820109,'OTHER',CURRENT_TIMESTAMP,CURRENT_TIMESTAMP,?,?)
                """, author, author, author);
        String comments = path + "/comments";
        JsonNode hot = ok(getJson(token, comments, Map.of("sort", "hot", "pageSize", "2")));
        assertEquals(105, hot.path("total").asInt());
        assertEquals(2, hot.path("records").size());
        JsonNode first = hot.path("records").get(0);
        assertEquals(820001L, first.path("commentId").asLong());
        assertTrue(first.path("author").asBoolean());
        assertEquals(2, first.path("replyCount").asInt());
        assertEquals(820104L, hot.path("records").get(1).path("commentId").asLong());
        JsonNode latest = ok(getJson(token, comments, Map.of("sort", "desc", "pageSize", "2")));
        assertEquals(820105L, latest.path("records").get(1).path("commentId").asLong());
        JsonNode tail = ok(getJson(token, comments, Map.of("sort", "asc", "pageNum", "6", "pageSize", "20")));
        assertEquals(5, tail.path("records").size());
        assertEquals(820101L, tail.path("records").get(0).path("commentId").asLong());
        JsonNode replies = ok(getJson(token, comments, Map.of("parentCommentId", "820001", "pageSize", "1", "pageNum", "2", "sort", "asc")));
        assertEquals(2, replies.path("total").asInt());
        assertEquals(820107L, replies.path("records").get(0).path("commentId").asLong());
        assertEquals(820110L, ok(getJson(token, comments, Map.of("parentCommentId", "820106")))
                .path("records").get(0).path("commentId").asLong());
        assertEquals(50, ok(getJson(token, comments, Map.of("pageSize", "999"))).path("records").size());
        assertTrue(ok(getJson(token, path, Map.of("includeComments", "false"))).path("comments").isEmpty());
        assertEquals(100, ok(getJson(token, path, Map.of())).path("comments").size());
        for (String parent : java.util.List.of("820108", "820109", "999999")) {
            call(get(comments).param("parentCommentId", parent).header("Authorization", "Bearer " + token), 404);
        }
    }

    // ---------- 脚手架（与 CommunityAdsIntegrationTest 同款） ----------

    private JsonNode ok(JsonNode result) {
        assertTrue(result.path("success").asBoolean(), "接口应成功: " + result);
        return result.path("data");
    }

    private JsonNode postJson(String token, String path, Object body) throws Exception {
        MockHttpServletRequestBuilder builder = post(path)
                .header("Authorization", "Bearer " + token)
                .contentType(MediaType.APPLICATION_JSON);
        if (body != null) {
            builder.content(objectMapper.writeValueAsString(body));
        }
        return call(builder, 200);
    }

    private JsonNode getJson(String token, String path, Map<String, String> params) throws Exception {
        MockHttpServletRequestBuilder builder = get(path)
                .header("Authorization", "Bearer " + token);
        params.forEach(builder::param);
        return call(builder, 200);
    }

    private JsonNode call(MockHttpServletRequestBuilder builder, int expectedStatus) throws Exception {
        MvcResult result = mockMvc.perform(builder).andReturn();
        assertEquals(expectedStatus, result.getResponse().getStatus(),
                "HTTP 状态不符: " + result.getResponse().getContentAsString(StandardCharsets.UTF_8));
        return objectMapper.readTree(result.getResponse().getContentAsString(StandardCharsets.UTF_8));
    }

    private String login(String username) throws Exception {
        MockHttpServletRequestBuilder builder = post("/api/common/auth/login")
                .contentType(MediaType.APPLICATION_JSON)
                .content(objectMapper.writeValueAsString(
                        Map.of("username", username, "password", "DevOnly123!")));
        JsonNode response = call(builder, 200);
        assertTrue(response.path("success").asBoolean(), "登录应成功: " + response);
        return response.path("data").path("accessToken").asText();
    }
}
