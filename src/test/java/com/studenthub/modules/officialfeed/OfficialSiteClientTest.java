package com.studenthub.modules.officialfeed;

import com.studenthub.modules.officialfeed.integration.OfficialSiteClient;
import org.jsoup.Jsoup;
import org.jsoup.nodes.Document;
import org.junit.jupiter.api.Test;

import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;

class OfficialSiteClientTest {
    private final OfficialSiteClient client = new OfficialSiteClient();
    private final String url = "https://jwc.mycc.edu.cn/info/1011/4003.htm";

    @Test
    void preservesInlineParagraphsLongTextTablesAndAttachmentsOutsideBody() {
        String longText = "长段落".repeat(1000) + "结束标记";
        var article = client.parseArticle(Jsoup.parse("""
                <title>测试通知-绵阳城市学院教务处</title>
                <div class="v_news_content"><h2>申请安排</h2><p><span>学校</span><span>通知</span>正文</p>
                <p>%s</p><ol><li>第一步</li><li>第二步</li></ol>
                <table><tr><th>类别</th><th>日期</th></tr><tr><td rowspan="2">报名</td><td>周一</td></tr>
                <tr><td>周二</td></tr></table><p>最后一段</p></div>
                <ul><li>附件【<a href="/system/_content/download.jsp?owner=1&amp;wbfileid=123">申请表.docx</a>】</li></ul>
                """.formatted(longText), url));
        assertNotNull(article);
        assertTrue(article.plainText().contains("学校通知正文"));
        assertTrue(article.plainText().contains(longText));
        assertTrue(article.blocks().stream().anyMatch(b -> b.text() != null && b.text().contains("| 报名 | 周二 |")));
        assertTrue(article.blocks().stream().anyMatch(b -> b.text() != null && b.text().contains("1. 第一步\n2. 第二步")));
        var attachments = article.blocks().stream().filter(b -> "ATTACHMENT".equals(b.type())).toList();
        assertEquals(1, attachments.size());
        assertEquals("https://jwc.mycc.edu.cn/system/_content/download.jsp?owner=1&wbfileid=123", attachments.get(0).url());
        assertEquals("申请表.docx", attachments.get(0).text());
    }

    @Test
    void recognizesSchoolDateLabelSoHistoricalArticlesAreNotTreatedAsNew() {
        var article = client.parseArticle(Jsoup.parse("<span>日期：2022-04-30</span><div class='v_news_content'><p>旧通知</p></div>", url));
        assertNotNull(article);
        assertEquals(java.time.LocalDateTime.of(2022, 4, 30, 0, 0), article.publishedAt());
    }

    @Test
    void findsEmbeddedPdfEvenWhenThereIsOrdinaryTextAndDeduplicatesAttachments() {
        var article = client.parseArticle(Jsoup.parse("""
                <div id="vsb_content"><p>收费标准请查看附件。</p><a href="/files/fees.pdf">收费标准.pdf</a></div>
                <a href="/files/fees.pdf">同一附件</a><script>showVsbpdfIframe('/files/fees.pdf', '1');</script>
                <a href="javascript:alert(1)">忽略</a>
                """, url));
        assertNotNull(article);
        assertEquals(1, article.blocks().stream().filter(b -> "ATTACHMENT".equals(b.type())).count());
        assertFalse(article.plainText().contains("alert"));
    }

    @Test
    void selectsNextNewestPageAndOnlyExpandsDirectCategoryChildren() {
        var pages = Map.of(
                "https://jwc.mycc.edu.cn/list.htm", "<a href='/info/1/90.htm#x'>最新</a><a href='/list/9.htm'>下一页</a><a href='/list/1.htm'>尾页</a>",
                "https://jwc.mycc.edu.cn/list/9.htm", "<a href='/info/1/89.htm'>次新</a>",
                "https://jwc.mycc.edu.cn/jxjs.htm", "<a href='/jxjs/kcsz.htm'>课程思政</a><a href='/jwgl/tzgg.htm'>其他导航</a>",
                "https://jwc.mycc.edu.cn/jxjs/kcsz.htm", "<a href='/info/1/88.htm'>建设文章</a>"
        );
        var stub = new OfficialSiteClient() {
            @Override protected Document fetchDocument(String u) {
                assertTrue(pages.containsKey(u), "不应抓取无关页面：" + u);
                return Jsoup.parse(pages.get(u), u);
            }
        };
        assertEquals(java.util.List.of("https://jwc.mycc.edu.cn/info/1/90.htm", "https://jwc.mycc.edu.cn/info/1/89.htm"),
                stub.discover("https://jwc.mycc.edu.cn/list.htm", 2));
        assertEquals(java.util.List.of("https://jwc.mycc.edu.cn/info/1/88.htm"), stub.discover("https://jwc.mycc.edu.cn/jxjs.htm", 1));
    }
}
