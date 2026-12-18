package com.studenthub.integration.jw.query;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.studenthub.common.ErrorCode;
import com.studenthub.exception.BusinessException;
import com.studenthub.modules.jwauth.config.JwProperties;
import org.jsoup.Jsoup;
import org.springframework.stereotype.Component;

import java.io.ByteArrayOutputStream;
import java.nio.ByteBuffer;
import java.util.concurrent.*;
import java.util.concurrent.Flow;
import java.net.URI;
import java.net.URLEncoder;
import java.net.http.*;
import java.nio.charset.*;
import java.time.Duration;
import java.util.*;

/** 查询专用传输层：禁止跟随跨站跳转、限制响应大小，不记录学校会话及个人响应。 */
@Component
public class JwQueryTransport {
    public static final Charset GBK = Charset.forName("GBK");
    private static final int MAX_BODY = 4 * 1024 * 1024;
    private final JwProperties properties;
    private final ObjectMapper json;

    public JwQueryTransport(JwProperties properties, ObjectMapper json) {
        this.properties = properties;
        this.json = json;
    }

    public List<JwOption> options(String cookie, String name, String parameters) {
        var form = new LinkedHashMap<String,String>();
        form.put("comboBoxName", name);
        form.put("paramValue", parameters);
        form.put("isYXB", "0"); form.put("isCDDW", "0"); form.put("isXQ", "0");
        if ("MsBuildingHouseXQ".equals(name)) form.put("isSXJD", "0");
        else { form.put("isDJKSLB", "0"); form.put("isZY", "0"); }
        String body = post(cookie, "/frame/droplist/getDropLists.action", form, StandardCharsets.UTF_8);
        try {
            var tree = json.readTree(body);
            if (tree == null || !tree.isArray()) throw upstream();
            var result = new ArrayList<JwOption>();
            var codes = new HashSet<String>();
            for (var item : tree) {
                String code = item.path("code").asText("").trim();
                String label = item.path("name").asText("").trim();
                if (code.isEmpty() || label.isEmpty() || !codes.add(code)) throw upstream();
                result.add(new JwOption(code, label));
            }
            return List.copyOf(result);
        } catch (BusinessException e) { throw e; }
        catch (Exception e) { throw upstream(); }
    }

    public String post(String cookie, String path, Map<String,String> form, Charset charset) {
        String encoded = form.entrySet().stream()
                .map(e -> URLEncoder.encode(e.getKey(), charset) + "=" + URLEncoder.encode(e.getValue(), charset))
                .collect(java.util.stream.Collectors.joining("&"));
        return request(cookie, path, encoded, charset);
    }

    private String request(String cookie, String path, String encoded, Charset charset) {
        try {
            URI uri = URI.create(properties.getJwBaseUrl() + path);
            var client = HttpClient.newBuilder().followRedirects(HttpClient.Redirect.NEVER)
                    .connectTimeout(Duration.ofSeconds(properties.getConnectTimeoutSeconds())).build();
            var req = HttpRequest.newBuilder(uri).timeout(Duration.ofSeconds(properties.getReadTimeoutSeconds()))
                    .header("Cookie", cookie).header("User-Agent", "Mozilla/5.0")
                    .header("Referer", properties.getJwBaseUrl() + "/frame/")
                    .header("Content-Type", "application/x-www-form-urlencoded; charset=" + charset.name())
                    .POST(HttpRequest.BodyPublishers.ofString(encoded, StandardCharsets.US_ASCII)).build();
            var pending = client.sendAsync(req, info -> new LimitedBody());
            HttpResponse<byte[]> response;
            try { response = pending.get(properties.getReadTimeoutSeconds(), TimeUnit.SECONDS); }
            catch (Exception e) { pending.cancel(true); throw e; }
            {
                int status = response.statusCode();
                String location = response.headers().firstValue("Location").orElse("").toLowerCase(Locale.ROOT);
                if (status == 401 || status == 403 || (status >= 300 && status < 400
                        && (location.contains("login") || location.contains("mcauth") || location.contains("sso.")))) {
                    throw new BusinessException(ErrorCode.JW_SESSION_EXPIRED);
                }
                if (status != 200) throw upstream();
                byte[] bytes = response.body();
                String body = decode(bytes, response.headers().firstValue("Content-Type").orElse(""));
                var document = Jsoup.parse(body);
                String text = document.text();
                if (text.contains("凭证已失效") || text.contains("会话已过期") || text.contains("请重新登录")
                        || !document.select("input[type=password]").isEmpty()) {
                    throw new BusinessException(ErrorCode.JW_SESSION_EXPIRED);
                }
                if (body.isBlank()) throw upstream();
                return body;
            }
        } catch (BusinessException e) { throw e; }
        catch (InterruptedException e) { Thread.currentThread().interrupt(); throw upstream(); }
        catch (Exception e) { throw upstream(); }
    }

    /** 有界订阅器：请求超时覆盖整个响应体，超过上限即取消下载。 */
    private static final class LimitedBody implements HttpResponse.BodySubscriber<byte[]> {
        private final CompletableFuture<byte[]> result = new CompletableFuture<>();
        private final ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        private Flow.Subscription subscription;
        public CompletionStage<byte[]> getBody() { return result; }
        public void onSubscribe(Flow.Subscription value) { subscription=value; value.request(1); }
        public void onNext(List<ByteBuffer> chunks) {
            for (ByteBuffer chunk : chunks) {
                if ((long)bytes.size()+chunk.remaining()>MAX_BODY) {
                    subscription.cancel(); result.completeExceptionally(new IllegalStateException("学校响应超过大小上限")); return;
                }
                byte[] part=new byte[chunk.remaining()]; chunk.get(part); bytes.writeBytes(part);
            }
            subscription.request(1);
        }
        public void onError(Throwable error) { result.completeExceptionally(error); }
        public void onComplete() { result.complete(bytes.toByteArray()); }
    }

    static String decode(byte[] bytes, String contentType) {
        var matcher = java.util.regex.Pattern.compile("charset=[\\\"']?([A-Za-z0-9_-]+)",
                java.util.regex.Pattern.CASE_INSENSITIVE).matcher(contentType);
        if (matcher.find()) {
            try { return new String(bytes, Charset.forName(matcher.group(1))); }
            catch (IllegalArgumentException ignored) { /* 未识别的上游编码进入兜底。 */ }
        }
        try {
            return StandardCharsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT)
                    .decode(java.nio.ByteBuffer.wrap(bytes)).toString();
        } catch (CharacterCodingException e) { return new String(bytes, GBK); }
    }

    public static BusinessException upstream() {
        return new BusinessException(ErrorCode.JW_QUERY_UNAVAILABLE);
    }
}
