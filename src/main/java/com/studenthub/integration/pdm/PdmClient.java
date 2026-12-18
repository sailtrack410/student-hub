package com.studenthub.integration.pdm;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.studenthub.modules.pdm.PdmException;
import com.studenthub.modules.pdm.config.PdmProperties;
import org.springframework.stereotype.Component;

import java.io.ByteArrayOutputStream;
import java.net.URI;
import java.net.URLEncoder;
import java.net.http.*;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.*;
import java.util.concurrent.*;
import java.util.concurrent.Flow;

/** Fixed origin, read-only path allowlist, no redirects/cookies, bounded response, no credential logging. */
@Component
public class PdmClient {
    private static final int MAX_BODY = 2 * 1024 * 1024;
    private static final Set<String> PATHS = Set.of("/user/getBaseInfo", "/user/getTutorInfo", "/my/todoList",
            "/note/list", "/note/queryPlanByDiaryId", "/note/detail", "/note/tutor/reviewList",
            "/term/goal/academicYearAndTerm", "/term/goal/detail", "/assessment/score/detail",
            "/achievement/student/abilityStatistics", "/achievement/student/statistics", "/my/achievement",
            "/common/myJob", "/common/myGraduation", "/my/cap/courses");
    private final PdmProperties properties;
    private final ObjectMapper json;
    private final HttpClient http;
    public PdmClient(PdmProperties properties, ObjectMapper json) {
        this.properties = properties; this.json = json;
        this.http = HttpClient.newBuilder().followRedirects(HttpClient.Redirect.NEVER)
                .connectTimeout(Duration.ofSeconds(Math.max(1, properties.getConnectTimeoutSeconds()))).build();
    }
    public JsonNode get(String token, String path, Map<String, String> params) {
        if (!PATHS.contains(path)) throw PdmException.invalid();
        String query = params.entrySet().stream().map(e -> encode(e.getKey()) + "=" + encode(e.getValue()))
                .collect(java.util.stream.Collectors.joining("&"));
        try {
            URI base = URI.create(properties.getBaseUrl());
            if (base.getHost() == null || base.getRawUserInfo() != null || base.getRawQuery() != null
                    || base.getRawFragment() != null || !(base.getPath().isEmpty() || base.getPath().equals("/")))
                throw PdmException.unavailable();
            // Plain HTTP is only accepted for loopback test fixtures.
            if (!"https".equals(base.getScheme()) && !("http".equals(base.getScheme())
                    && Set.of("127.0.0.1", "localhost", "[::1]").contains(base.getHost()))) throw PdmException.unavailable();
            URI uri = base.resolve("/pdmAdmin" + path + (query.isEmpty() ? "" : "?" + query));
            var request = HttpRequest.newBuilder(uri).timeout(Duration.ofSeconds(Math.max(1, properties.getReadTimeoutSeconds())))
                    .header("Authorization", "Bearer " + token).header("Accept", "application/json")
                    .header("X-Requested-With", "XMLHttpRequest").GET().build();
            var pending = http.sendAsync(request, info -> new LimitedBody());
            HttpResponse<byte[]> response;
            try { response = pending.get(Math.max(1, properties.getReadTimeoutSeconds()), TimeUnit.SECONDS); }
            catch (InterruptedException e) { pending.cancel(true); Thread.currentThread().interrupt(); throw PdmException.unavailable(); }
            catch (Exception e) { pending.cancel(true); throw PdmException.unavailable(); }
            if (response.statusCode() == 401) throw PdmException.expired();
            if (response.statusCode() != 200) throw PdmException.unavailable();
            JsonNode body = json.readTree(response.body());
            if (body == null || !body.isObject() || !body.hasNonNull("code")) throw PdmException.unavailable();
            String code = body.path("code").asText();
            if ("401".equals(code)) throw PdmException.expired();
            if (!"200".equals(code)) throw PdmException.unavailable();
            return body;
        } catch (PdmException e) { throw e; }
        catch (Exception e) { throw PdmException.unavailable(); }
    }
    private static String encode(String text) { return URLEncoder.encode(text, StandardCharsets.UTF_8); }
    private static final class LimitedBody implements HttpResponse.BodySubscriber<byte[]> {
        private final CompletableFuture<byte[]> result = new CompletableFuture<>();
        private final ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        private Flow.Subscription subscription;
        public CompletionStage<byte[]> getBody() { return result; }
        public void onSubscribe(Flow.Subscription s) { subscription = s; s.request(1); }
        public void onNext(List<ByteBuffer> buffers) {
            for (var buffer : buffers) {
                if (buffer.remaining() > MAX_BODY - bytes.size()) { subscription.cancel(); result.completeExceptionally(new IllegalStateException("PDM response too large")); return; }
                byte[] data = new byte[buffer.remaining()]; buffer.get(data); bytes.writeBytes(data);
            }
            subscription.request(1);
        }
        public void onError(Throwable error) { result.completeExceptionally(error); }
        public void onComplete() { result.complete(bytes.toByteArray()); }
    }
}
