package com.studenthub.modules.community;

import com.fasterxml.jackson.databind.JsonNode;
import com.studenthub.modules.officialfeed.integration.OfficialSiteClient;
import org.jsoup.Jsoup;
import org.junit.jupiter.api.Test;
import org.springframework.test.context.bean.override.mockito.MockitoBean;

import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.when;

class OfficialFeedRichContentIntegrationTest extends AdminApiTestSupport {
    @MockitoBean private OfficialSiteClient siteClient;

    @Test
    void sourcesAndTextOnlyImportKeepFullFormattingAndAttachmentsAfterSaveAndPublish() throws Exception {
        String token = login("admin");
        JsonNode sources = ok(getJson("/api/admin/official-feed/sources", token, Map.of()));
        assertTrue(sources.size() >= 14, "保留内置资讯来源，允许其他测试新增来源");
        assertTrue(sources.findValuesAsText("sourceName").contains("商学院·学院新闻"));
        assertTrue(java.util.stream.StreamSupport.stream(sources.spliterator(), false)
                .anyMatch(s -> s.path("sourceName").asText().equals("教务处·高教信息") && s.path("enabled").asBoolean()));

        String url = "https://jwc.mycc.edu.cn/info/1011/999999.htm";
        String last = "最后段落不能丢失";
        var article = new OfficialSiteClient().parseArticle(Jsoup.parse(
                "<title>长文测试-绵阳城市学院</title><div class='v_news_content'><h2>申请安排</h2><p>"
                        + "学校长文正文".repeat(1000) + "</p><p>" + last
                        + "</p><table><tr><th>项目</th><th>时间</th></tr><tr><td>选课</td><td>周五</td></tr></table></div>"
                        + "<a href='/system/_content/download.jsp?wbfileid=123'>选课申请.docx</a>", url));
        when(siteClient.fetchArticle(url)).thenReturn(article);
        JsonNode draft = ok(postJson("/api/admin/official-feed/articles/import-url", token,
                Map.of("url", url, "sourceId", 8005, "copyrightConfirmed", true)));
        String id = draft.path("id").asText();
        assertTrue(draft.path("plainText").asText().length() > 6000);
        assertTrue(draft.path("plainText").asText().contains(last));
        assertEquals(1, countType(draft.path("blocks"), "ATTACHMENT"));
        assertEquals(0, draft.path("imageCount").asInt());

        JsonNode saved = ok(putJson("/api/admin/official-feed/articles/" + id, token,
                Map.of("title", "只改标题", "plainText", draft.path("plainText").asText())));
        assertEquals(draft.path("blocks"), saved.path("blocks"), "未修改正文时必须保留块顺序和排版");
        JsonNode published = ok(postJson("/api/admin/official-feed/articles/" + id + "/publish", token, null));
        JsonNode detail = ok(getJson("/api/app/community/posts/" + published.path("postId").asText(), token, Map.of())).path("post");
        assertEquals("ARTICLE", detail.path("postType").asText());
        assertEquals(draft.path("blocks"), detail.path("contentBlocks"));
        assertTrue(detail.path("contentBlocks").toString().contains(last));
        assertTrue(detail.path("contentBlocks").toString().contains("download.jsp?wbfileid=123"));

        var refreshedArticle = new OfficialSiteClient().parseArticle(Jsoup.parse(
                "<title>重新抓取后的标题</title><div class='v_news_content'><p>修复后的正文</p></div><a href='/new.pdf'>新附件.pdf</a>", url));
        when(siteClient.fetchArticle(url)).thenReturn(refreshedArticle);
        JsonNode refreshed = ok(postJson("/api/admin/official-feed/articles/" + id + "/refresh", token, null));
        assertEquals(published.path("postId"), refreshed.path("postId"), "重新抓取不得重复发帖");
        assertEquals("PUBLISHED", refreshed.path("status").asText());
        JsonNode newDetail = ok(getJson("/api/app/community/posts/" + published.path("postId").asText(), token, Map.of())).path("post");
        assertTrue(newDetail.path("contentBlocks").toString().contains("新附件.pdf"));
        when(siteClient.fetchArticle(url)).thenThrow(new IllegalStateException("学校网站暂时不可用"));
        JsonNode failedRefresh = ok(postJson("/api/admin/official-feed/articles/" + id + "/refresh", token, null));
        assertEquals("PUBLISHED", failedRefresh.path("status").asText());
        assertTrue(failedRefresh.path("errorMessage").asText().contains("已保留原帖"));
        JsonNode keptDetail = ok(getJson("/api/app/community/posts/" + published.path("postId").asText(), token, Map.of())).path("post");
        assertEquals(newDetail.path("contentBlocks"), keptDetail.path("contentBlocks"));
        org.mockito.Mockito.doReturn(refreshedArticle).when(siteClient).fetchArticle(url);
        JsonNode recovered = ok(postJson("/api/admin/official-feed/articles/" + id + "/refresh", token, null));
        assertTrue(recovered.path("errorMessage").isNull(), "重新抓取成功必须清除旧错误");
    }

    @Test
    void automaticSyncKeepsPreviewAndDoesNotDuplicateAnArticleAcrossSources() throws Exception {
        String token = login("admin");
        String url = "https://jwc.mycc.edu.cn/info/1011/999998.htm";
        var article = new OfficialSiteClient().parseArticle(Jsoup.parse(
                "<title>自动同步测试</title><div class='v_news_content'><p>同步正文</p></div><a href='/sync.pdf'>同步附件.pdf</a>", url));
        when(siteClient.discover("https://jwc.mycc.edu.cn/jwgl/jxdt.htm", 1)).thenReturn(java.util.List.of(url));
        when(siteClient.discover("https://jwc.mycc.edu.cn/jxjs.htm", 1)).thenReturn(java.util.List.of(url));
        when(siteClient.fetchArticle(url)).thenReturn(article);
        JsonNode sync = ok(postJson("/api/admin/official-feed/sources/8004/sync", token, null));
        assertEquals(1, sync.path("published").asInt());
        JsonNode records = ok(getJson("/api/admin/official-feed/articles", token, Map.of("sourceId", "8004"))).path("records");
        JsonNode preview = ok(getJson("/api/admin/official-feed/articles/" + records.get(0).path("id").asText() + "/preview", token, Map.of()));
        assertTrue(preview.path("blocks").size() > 0);
        assertEquals(1, countType(preview.path("blocks"), "ATTACHMENT"));
        JsonNode otherSource = ok(postJson("/api/admin/official-feed/sources/8006/sync", token, null));
        assertEquals(0, otherSource.path("published").asInt());
        assertEquals(0, otherSource.path("failed").asInt());
    }

    private long countType(JsonNode blocks, String type) {
        return java.util.stream.StreamSupport.stream(blocks.spliterator(), false)
                .filter(b -> type.equals(b.path("type").asText())).count();
    }
}
