package com.studenthub.modules.appversion;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.studenthub.modules.appversion.service.AppVersionService;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.test.context.ActiveProfiles;

import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.TimeUnit;

import static org.junit.jupiter.api.Assertions.*;

/** 通过真实随机端口执行开发机脚本；只使用隔离的 H2 库、测试证书及测试渠道。 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
@ActiveProfiles("test")
class AppVersionPublisherIntegrationTest {
    @LocalServerPort int port;
    @Autowired ObjectMapper json;
    @Autowired AppVersionService service;
    @TempDir Path temp;

    @Test
    void draftIsDefaultAndRepeatedUploadReusesSameVersion() throws Exception {
        String channel = channel(), token = login();
        Result first = publish(channel, token, "v1", false);
        assertEquals(0, first.code, first.output);
        assertTrue(first.output.contains("DRAFT："), first.output);
        Result second = publish(channel, token, "v1", false);
        assertEquals(0, second.code, second.output);
        var rows = service.list("ANDROID", null).stream().filter(v -> channel.equals(v.channel())).toList();
        assertEquals(1, rows.size());
        assertEquals("DRAFT", rows.get(0).status());
        assertNull(service.check("ANDROID", channel, 0).latest());
    }

    @Test
    void explicitPublishVerifiesRealPublicDownloadAndRejectsDifferentBytesForPublishedCode() throws Exception {
        String channel = channel(), token = login();
        Result first = publish(channel, token, "v1", true);
        assertEquals(0, first.code, first.output);
        assertTrue(first.output.contains("公开下载大小和 SHA-256 校验通过"), first.output);
        var original = service.check("ANDROID", channel, 0).latest();
        assertNotNull(original);
        Result repeat = publish(channel, token, "v1", true);
        assertEquals(0, repeat.code, repeat.output);
        assertEquals(original.id(), service.check("ANDROID", channel, 0).latest().id());
        service.offline(original.id());
        Result restored = publish(channel, token, "v1", true);
        assertEquals(0, restored.code, restored.output);
        assertEquals(original.id(), service.check("ANDROID", channel, 0).latest().id());
        Result changed = publish(channel, token, "v1-repacked", true);
        assertEquals(1, changed.code, changed.output);
        assertTrue(changed.output.contains("相同版本号已经发布过不同安装包"), changed.output);
        assertEquals(original.packageSha256(), service.check("ANDROID", channel, 0).latest().packageSha256());
    }

    @Test
    void invalidCredentialsDoNotCreateOrPublishAnything() throws Exception {
        String channel = channel();
        Result result = publish(channel, "invalid-test-token", "v1", true);
        assertEquals(1, result.code, result.output);
        assertFalse(service.list("ANDROID", null).stream().anyMatch(v -> channel.equals(v.channel())));
        assertFalse(result.output.contains("invalid-test-token"));
    }

    private String login() throws Exception {
        var request = HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + port + "/api/common/auth/login"))
                .header("Content-Type", "application/json")
                .POST(HttpRequest.BodyPublishers.ofString("{\"username\":\"admin\",\"password\":\"DevOnly123!\"}")).build();
        var response = HttpClient.newHttpClient().send(request, HttpResponse.BodyHandlers.ofString());
        assertEquals(200, response.statusCode());
        return json.readTree(response.body()).path("data").path("accessToken").asText();
    }

    private Result publish(String channel, String token, String fixture, boolean release) throws Exception {
        Path apk = temp.resolve(fixture + ".apk"), notes = temp.resolve("notes.txt"), log = temp.resolve(UUID.randomUUID() + ".log");
        Files.write(apk, ApkFixtures.read(fixture)); Files.writeString(notes, "真实链路测试更新说明");
        List<String> command = new ArrayList<>(List.of("python3", "tools/publish_app.py", "--base-url", "http://127.0.0.1:" + port,
                "--apk", apk.toString(), "--notes-file", notes.toString(), "--channel", channel));
        if (release) command.add("--publish");
        var builder = new ProcessBuilder(command).redirectErrorStream(true).redirectOutput(log.toFile());
        builder.environment().put("STUDENTHUB_ADMIN_TOKEN", token);
        var process = builder.start();
        if (!process.waitFor(40, TimeUnit.SECONDS)) { process.destroyForcibly(); fail("发布脚本未在 40 秒内结束"); }
        return new Result(process.exitValue(), Files.readString(log));
    }
    private record Result(int code, String output) { }
    private static String channel() { return "CLI_" + UUID.randomUUID().toString().substring(0, 8).toUpperCase(); }
}
