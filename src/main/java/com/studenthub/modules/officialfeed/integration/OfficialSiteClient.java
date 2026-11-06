package com.studenthub.modules.officialfeed.integration;

import com.studenthub.common.ErrorCode;
import com.studenthub.exception.BusinessException;
import lombok.extern.slf4j.Slf4j;
import org.jsoup.Connection;
import org.jsoup.Jsoup;
import org.jsoup.nodes.Document;
import org.jsoup.nodes.Element;
import org.jsoup.nodes.Node;
import org.jsoup.nodes.TextNode;
import org.springframework.stereotype.Component;

import java.net.URI;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.LocalTime;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeMap;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * 学校官网（*.mycc.edu.cn）通知抓取：列表发现、正文/图片解析。
 * 仅允许本校域名，重定向后再次校验；正文按原始顺序产出 TEXT/IMAGE 块。
 */
@Slf4j
@Component
public class OfficialSiteClient {

    private static final String USER_AGENT =
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 student-hub-official/1.0";
    private static final int TIMEOUT_MS = 15_000;
    private static final int MAX_BODY_BYTES = 8 * 1024 * 1024;
    private static final int MAX_IMAGES = 9;

    private static final Pattern ARTICLE_PATH = Pattern.compile("^https?://([a-z0-9-]+\\.)*mycc\\.edu\\.cn/info/\\d+/\\d+\\.htm$");
    private static final Pattern PUBLISH_DATE = Pattern.compile(
            "(?:发布(?:时间|日期)|日期|时间)[:：]?\\s*(\\d{4})[-年/.](\\d{1,2})[-月/.](\\d{1,2})(?:\\s+(\\d{1,2}):(\\d{2}))?");
    private static final Set<String> BLOCK_TAGS = Set.of(
            "p", "div", "li", "tr", "h1", "h2", "h3", "h4", "h5", "h6",
            "section", "article", "table", "blockquote", "ul", "ol");

    /** 供管理端保存来源时校验地址，不发起请求。 */
    public void validateSourceUrl(String url) {
        validateUrl(url);
    }

    public List<String> discover(String listUrl, int maxPages) {
        validateUrl(listUrl);
        int pages = Math.max(1, Math.min(maxPages <= 0 ? 1 : maxPages, 5));
        LinkedHashSet<String> articles = new LinkedHashSet<>();
        List<Map.Entry<Integer, String>> pageLinks = new ArrayList<>();
        Document first = fetchDocument(listUrl);
        collectArticles(first, articles);
        // 部分一级栏目只是导航（例如教学建设），仅展开其直接子栏目，避免抓取整站导航。
        if (articles.isEmpty()) {
            String prefix = listUrl.replaceAll("\\.htm$", "") + "/";
            Set<String> categories = new LinkedHashSet<>();
            for (Element anchor : first.select("a[href]")) {
                String href = anchor.absUrl("href");
                if (href.startsWith(prefix) && href.endsWith(".htm")
                        && !href.matches(".*/\\d+\\.htm$") && categories.size() < 12) {
                    categories.add(href);
                }
            }
            for (String category : categories) {
                collectArticles(fetchDocument(category), articles);
            }
        }
        pageLinks.addAll(pagination(first, listUrl));
        for (int i = 0; i < Math.min(pages - 1, pageLinks.size()); i++) {
            Document page = fetchDocument(pageLinks.get(i).getValue());
            collectArticles(page, articles);
        }
        return new ArrayList<>(articles);
    }

    public OfficialArticle fetchArticle(String url) {
        validateUrl(url);
        Document doc = fetchDocument(url);
        Element content = doc.selectFirst(".v_news_content");
        if (content == null) {
            content = doc.selectFirst("[id^=vsb_content]");
        }
        if (content == null) {
            return null;
        }
        return parseArticle(doc);
    }

    /** 与真实抓取共用的解析入口，也用于保存的学校网页回归测试。 */
    public OfficialArticle parseArticle(Document doc) {
        Element content = doc.selectFirst(".v_news_content");
        if (content == null) content = doc.selectFirst("[id^=vsb_content]");
        if (content == null) return null;
        List<OfficialBlock> blocks = new ArrayList<>();
        StringBuilder buffer = new StringBuilder();
        walk(content, blocks, buffer);
        flush(buffer, blocks);
        // 附件通常在正文容器之外，而且 download.jsp 没有文件扩展名。
        collectAttachments(doc, blocks);
        if (blocks.isEmpty()) blocks.addAll(fallbackBlocks(doc, content));
        if (blocks.isEmpty()) {
            return null;
        }
        StringBuilder plain = new StringBuilder();
        for (OfficialBlock block : blocks) {
            if (block.isText() || "ATTACHMENT".equals(block.type())) {
                if (!plain.isEmpty()) {
                    plain.append('\n').append('\n');
                }
                plain.append(block.text());
                if ("ATTACHMENT".equals(block.type())) plain.append("：").append(block.url());
            }
        }
        String title = cleanTitle(doc.title());
        if (title.isBlank()) {
            title = plain.length() > 40 ? plain.substring(0, 40) : plain.toString();
        }
        return new OfficialArticle(title, parsePublishedAt(doc.text()), List.copyOf(blocks), plain.toString());
    }

    public DownloadedImage fetchImage(String url) {
        validateUrl(url);
        try {
            Connection.Response response = Jsoup.connect(url)
                    .userAgent(USER_AGENT)
                    .timeout(TIMEOUT_MS)
                    .maxBodySize(MAX_BODY_BYTES)
                    .ignoreContentType(true)
                    .followRedirects(true)
                    .execute();
            validateUrl(response.url().toString());
            byte[] bytes = response.bodyAsBytes();
            String contentType = response.contentType();
            if (bytes.length == 0 || contentType == null) {
                return null;
            }
            String normalized = contentType.toLowerCase();
            if (!normalized.startsWith("image/")) {
                return null;
            }
            return new DownloadedImage(bytes, normalized.split(";")[0].trim(), fileNameOf(url, normalized));
        } catch (Exception exception) {
            log.warn("官网图片下载失败, url={}, reason={}", url, exception.getMessage());
            return null;
        }
    }

    protected Document fetchDocument(String url) {
        try {
            Connection.Response response = Jsoup.connect(url)
                    .userAgent(USER_AGENT)
                    .timeout(TIMEOUT_MS)
                    .maxBodySize(MAX_BODY_BYTES)
                    .followRedirects(true)
                    .execute();
            validateUrl(response.url().toString());
            return response.parse();
        } catch (BusinessException exception) {
            throw exception;
        } catch (Exception exception) {
            throw new BusinessException(ErrorCode.INTERNAL_ERROR, "抓取学校官网失败：" + exception.getMessage());
        }
    }

    private void collectArticles(Document doc, LinkedHashSet<String> articles) {
        for (Element anchor : doc.select("a[href]")) {
            String url = anchor.absUrl("href").split("[?#]", 2)[0];
            if (!url.isBlank() && ARTICLE_PATH.matcher(url).matches()) {
                articles.add(url.split("#")[0]);
            }
        }
    }

    /** 翻页链接：栏目路径下的 /N.htm，按页码升序；第 1 页为列表页本身。 */
    private List<Map.Entry<Integer, String>> pagination(Document doc, String listUrl) {
        String prefix = listUrl.replaceAll("\\.htm$", "") + "/";
        TreeMap<Integer, String> pages = new TreeMap<>();
        for (Element anchor : doc.select("a[href]")) {
            String url = anchor.absUrl("href");
            if (url.startsWith(prefix) && url.matches(".*/\\d+\\.htm$")) {
                String file = url.substring(url.lastIndexOf('/') + 1);
                try {
                    pages.put(Integer.parseInt(file.substring(0, file.length() - 4)), url);
                } catch (NumberFormatException ignored) {
                    // 非页码链接忽略
                }
            }
        }
        return new ArrayList<>(pages.descendingMap().entrySet());
    }

    /** 正文为空时的兜底：内嵌 PDF、附件链接或正文纯文本（部分公示整页只有 PDF）。 */
    private List<OfficialBlock> fallbackBlocks(Document doc, Element content) {
        List<OfficialBlock> blocks = new ArrayList<>();
        if (blocks.isEmpty()) {
            String text = content.text().replace('\u00a0', ' ')
                    .replaceAll("[\\s\\p{Z}]+", " ").trim();
            if (text.length() > 10) {
                blocks.add(OfficialBlock.text(text));
            }
        }
        return blocks;
    }

    private String resolve(String base, String raw) {
        try {
            return URI.create(base).resolve(raw).toString();
        } catch (Exception ignored) {
            return raw;
        }
    }

    private void walk(Node node, List<OfficialBlock> blocks, StringBuilder buffer) {
        for (Node child : node.childNodes()) {
            if (child instanceof TextNode textNode) {
                // 不给相邻 span 强加空格，避免中文与数字被拆开；保留原文真实空白。
                buffer.append(escapeMarkdown(textNode.getWholeText().replaceAll("[\\s\\p{Z}]+", " ")));
                continue;
            }
            if (!(child instanceof Element element)) {
                continue;
            }
            String tag = element.tagName().toLowerCase();
            if (Set.of("script", "style", "noscript").contains(tag) || element.hasAttr("hidden")) {
                continue;
            }
            if ("a".equals(tag)) {
                String href = element.absUrl("href");
                if (isAttachment(href)) {
                    flush(buffer, blocks);
                    addAttachment(blocks, element.text(), href);
                } else if (isHttpUrl(href)) {
                    buffer.append('[').append(escapeMarkdown(element.text())).append("](")
                            .append(markdownUrl(href)).append(')');
                } else {
                    walk(element, blocks, buffer);
                }
                continue;
            }
            if ("table".equals(tag)) {
                flush(buffer, blocks);
                buffer.append(tableMarkdown(element));
                flush(buffer, blocks);
                continue;
            }
            if ("ul".equals(tag) || "ol".equals(tag)) {
                flush(buffer, blocks);
                buffer.append(listMarkdown(element, 0));
                flush(buffer, blocks);
                continue;
            }
            if ("img".equals(tag)) {
                flush(buffer, blocks);
                String primary = element.absUrl("src");
                String src = primary.isBlank() ? element.absUrl("data-src") : primary;
                if (src.startsWith("http") && blocks.stream().filter(OfficialBlock::isImage)
                        .noneMatch(block -> block.imageUrl().equals(src))
                        && blocks.stream().filter(OfficialBlock::isImage).count() < MAX_IMAGES) {
                    blocks.add(OfficialBlock.image(src));
                }
                continue;
            }
            if ("br".equals(tag)) {
                buffer.append("\n\n");
                continue;
            }
            if (Set.of("b", "strong", "em", "i").contains(tag)) {
                String marker = ("b".equals(tag) || "strong".equals(tag)) ? "**" : "*";
                if (!element.text().isBlank()) {
                    buffer.append(marker);
                    walk(element, blocks, buffer);
                    buffer.append(marker);
                }
                continue;
            }
            if (BLOCK_TAGS.contains(tag)) {
                flush(buffer, blocks);
                if (tag.matches("h[1-6]")) buffer.append("#".repeat(Integer.parseInt(tag.substring(1)))).append(' ');
                walk(element, blocks, buffer);
                flush(buffer, blocks);
            } else {
                walk(element, blocks, buffer);
            }
        }
    }

    private void flush(StringBuilder buffer, List<OfficialBlock> blocks) {
        String text = buffer.toString().replace('\u00a0', ' ')
                .replaceAll("[\\t\\x0B\\f\\r]+", " ")
                .replaceAll(" *\\n", "\n").replaceAll("\\n{3,}", "\n\n").trim();
        buffer.setLength(0);
        if (text.isEmpty()) {
            return;
        }
        blocks.add(OfficialBlock.markdown(text));
    }

    private String listMarkdown(Element list, int depth) {
        StringBuilder result = new StringBuilder();
        int number = 1;
        for (Element li : list.children()) {
            if (!"li".equals(li.tagName())) continue;
            Element copy = li.clone();
            copy.select("ul,ol").remove();
            result.append("  ".repeat(depth)).append("ol".equals(list.tagName()) ? number++ + ". " : "- ")
                    .append(escapeMarkdown(copy.text())).append('\n');
            for (Element child : li.children()) {
                if (Set.of("ul", "ol").contains(child.tagName())) result.append(listMarkdown(child, depth + 1));
            }
        }
        return result.toString();
    }

    private String tableMarkdown(Element table) {
        List<List<String>> rows = new ArrayList<>();
        Map<Integer, String> spans = new LinkedHashMap<>();
        Map<Integer, Integer> remaining = new LinkedHashMap<>();
        for (Element tr : table.select("tr")) {
            List<String> row = new ArrayList<>();
            int col = 0;
            for (Element cell : tr.children()) {
                if (!Set.of("td", "th").contains(cell.tagName())) continue;
                while (remaining.getOrDefault(col, 0) > 0) {
                    row.add(spans.get(col)); remaining.put(col, remaining.get(col) - 1); col++;
                }
                int columns = span(cell, "colspan");
                int lines = span(cell, "rowspan");
                String value = escapeMarkdown(cell.text()).replace("|", "\\|");
                for (int i = 0; i < columns; i++, col++) {
                    row.add(value);
                    if (lines > 1) { spans.put(col, value); remaining.put(col, lines - 1); }
                }
            }
            while (remaining.getOrDefault(col, 0) > 0) {
                row.add(spans.get(col)); remaining.put(col, remaining.get(col) - 1); col++;
            }
            if (!row.isEmpty()) rows.add(row);
        }
        if (rows.isEmpty()) return "";
        int width = rows.stream().mapToInt(List::size).max().orElse(1);
        StringBuilder result = new StringBuilder();
        for (int i = 0; i < rows.size(); i++) {
            List<String> row = rows.get(i);
            while (row.size() < width) row.add("");
            result.append("| ").append(String.join(" | ", row)).append(" |\n");
            if (i == 0) result.append("| ").append(String.join(" | ", java.util.Collections.nCopies(width, "---"))).append(" |\n");
        }
        return result.toString();
    }

    private int span(Element cell, String attribute) {
        try { return Math.max(1, Math.min(50, Integer.parseInt(cell.attr(attribute)))); }
        catch (NumberFormatException ignored) { return 1; }
    }

    private void collectAttachments(Document doc, List<OfficialBlock> blocks) {
        for (Element anchor : doc.select("a[href]")) {
            String href = anchor.absUrl("href");
            if (isAttachment(href)) addAttachment(blocks, anchor.text(), href);
        }
        for (Element frame : doc.select("iframe[src],embed[src],object[data]")) {
            String href = frame.absUrl(frame.hasAttr("data") ? "data" : "src");
            if (isAttachment(href)) addAttachment(blocks, "正文附件", href);
        }
        Matcher pdf = Pattern.compile("showVsbpdfIframe\\(\\s*['\"]([^'\"]+)['\"]").matcher(doc.html());
        while (pdf.find()) addAttachment(blocks, "正文 PDF", resolve(doc.baseUri(), pdf.group(1)));
    }

    private void addAttachment(List<OfficialBlock> blocks, String label, String href) {
        if (!isHttpUrl(href) || blocks.stream().anyMatch(b -> "ATTACHMENT".equals(b.type()) && href.equals(b.url()))) return;
        blocks.add(OfficialBlock.attachment(label == null || label.isBlank() ? "附件" : label.trim(), href));
    }

    private boolean isAttachment(String href) {
        return isHttpUrl(href) && (href.contains("/system/_content/download.jsp")
                || href.matches("(?i).*\\.(pdf|docx?|xlsx?|pptx?|zip|rar|7z|txt)([?#].*)?$"));
    }

    private boolean isHttpUrl(String href) {
        try { URI uri = URI.create(href); return Set.of("http", "https").contains(uri.getScheme()) && uri.getHost() != null; }
        catch (Exception ignored) { return false; }
    }

    private String markdownUrl(String href) { return href.replace("(", "%28").replace(")", "%29").replace(" ", "%20"); }

    private String escapeMarkdown(String text) { return text.replace("\\", "\\\\").replace("*", "\\*").replace("[", "\\[").replace("]", "\\]").replace("`", "\\`").replace("<", "&lt;").replace(">", "&gt;"); }

    private LocalDateTime parsePublishedAt(String pageText) {
        Matcher matcher = PUBLISH_DATE.matcher(pageText);
        if (!matcher.find()) {
            return null;
        }
        try {
            LocalDate date = LocalDate.of(Integer.parseInt(matcher.group(1)),
                    Integer.parseInt(matcher.group(2)), Integer.parseInt(matcher.group(3)));
            LocalTime time = matcher.group(4) == null
                    ? LocalTime.MIN
                    : LocalTime.of(Integer.parseInt(matcher.group(4)), Integer.parseInt(matcher.group(5)));
            return LocalDateTime.of(date, time);
        } catch (Exception ignored) {
            return null;
        }
    }

    private String cleanTitle(String title) {
        if (title == null) {
            return "";
        }
        return title.replaceAll("\\s+", " ")
                .replaceAll("\\s*[-—]\\s*绵阳城市学院.*$", "").trim();
    }

    private String fileNameOf(String url, String contentType) {
        String path = URI.create(url).getPath();
        String name = path.substring(path.lastIndexOf('/') + 1);
        if (name.isBlank() || !name.contains(".")) {
            String ext = contentType.contains("png") ? "png" : (contentType.contains("webp") ? "webp" : "jpg");
            return "notice." + ext;
        }
        return name.length() > 80 ? name.substring(name.length() - 80) : name;
    }

    private void validateUrl(String url) {
        try {
            URI uri = URI.create(url);
            if (!"http".equalsIgnoreCase(uri.getScheme()) && !"https".equalsIgnoreCase(uri.getScheme())) {
                throw new BusinessException(ErrorCode.INVALID_PARAMETER, "仅支持 http/https 地址");
            }
            String host = uri.getHost();
            if (host == null || !(host.equals("mycc.edu.cn") || host.endsWith(".mycc.edu.cn"))) {
                throw new BusinessException(ErrorCode.INVALID_PARAMETER, "仅允许抓取学校官网域名");
            }
        } catch (IllegalArgumentException exception) {
            throw new BusinessException(ErrorCode.INVALID_PARAMETER, "地址格式不合法");
        }
    }

    public record OfficialArticle(String title, LocalDateTime publishedAt, List<OfficialBlock> blocks,
                                  String plainText) {
    }

    public record OfficialBlock(String type, String text, String imageUrl, String url) {
        public OfficialBlock(String type, String text, String imageUrl) { this(type, text, imageUrl, null); }
        public static OfficialBlock text(String text) {
            return new OfficialBlock("TEXT", text, null);
        }

        public static OfficialBlock image(String imageUrl) {
            return new OfficialBlock("IMAGE", null, imageUrl);
        }

        public static OfficialBlock markdown(String text) { return new OfficialBlock("MARKDOWN", text, null); }

        public static OfficialBlock attachment(String label, String url) { return new OfficialBlock("ATTACHMENT", label, null, url); }

        public boolean isText() {
            return "TEXT".equals(type) || "MARKDOWN".equals(type);
        }

        public boolean isImage() {
            return "IMAGE".equals(type);
        }
    }

    public record DownloadedImage(byte[] bytes, String contentType, String fileName) {
    }
}
