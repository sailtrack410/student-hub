package com.studenthub.modules.appversion;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.studenthub.exception.BusinessException;
import com.studenthub.integration.storage.OssBinaryStorage;
import com.studenthub.modules.appversion.controller.dto.*;
import com.studenthub.modules.appversion.service.*;
import com.studenthub.modules.file.config.FileProperties;
import org.junit.jupiter.api.*;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;
import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;
import java.io.ByteArrayInputStream;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.time.Instant;
import java.util.*;
import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest(properties = {"APP_RELEASE_DIRECT_UPLOAD_ENABLED=true", "APP_RELEASE_CALLBACK_SECRET=direct-upload-test-secret-at-least-32-characters"})
@AutoConfigureMockMvc
@ActiveProfiles("test")
class AppPackageDirectUploadIntegrationTest {
    static final String SECRET = "direct-upload-test-secret-at-least-32-characters";
    @Autowired AppPackageUploadService uploads;
    @Autowired AppVersionService versions;
    @Autowired FileProperties files;
    @Autowired ObjectMapper json;
    @Autowired MockMvc mvc;
    @MockitoBean OssBinaryStorage oss;
    byte[] apk = ApkFixtures.read("v1");

    @BeforeEach void setup() {
        files.setStorage("oss"); files.setOssBucket("fixture-bucket");
        when(oss.beginReleaseUpload(anyString())).thenReturn("oss-multipart-id");
        when(oss.releaseUploadUrls(anyString(), anyString(), anyInt())).thenReturn(List.of(new OssBinaryStorage.UploadPart(1, "https://fixture-bucket.example/part")));
        when(oss.releaseObject(anyString())).thenReturn(new OssBinaryStorage.ReleaseObject(apk.length, "fixture-etag"));
    }
    @AfterEach void resetStorage() { files.setStorage("local"); }

    @Test void createsNoVersionUntilSignedCloudResultAndDuplicateCallbackIsIdempotent() throws Exception {
        String channel = channel();
        var task = uploads.create(request(channel, null));
        assertEquals("UPLOADING", task.status()); assertEquals(1, task.parts().size());
        assertFalse(versions.list("ANDROID", null).stream().anyMatch(v -> channel.equals(v.channel())));
        assertEquals("VERIFYING", uploads.complete(task.id()).status());
        callback(result(task.id(), "READY"));
        var ready = uploads.get(task.id());
        assertEquals("READY", ready.status()); assertTrue(ready.version().hasPackage());
        assertEquals("DRAFT", ready.version().status()); assertEquals(1, ready.version().versionCode());
        callback(result(task.id(), "READY"));
        assertEquals(1, versions.list("ANDROID", null).stream().filter(v -> channel.equals(v.channel())).count());
        verify(oss, never()).get(anyString());
        verify(oss, never()).putStream(anyString(), any(), anyLong(), anyString());
    }

    @Test void cloudVerificationPreservesUserDraftNotesAndSettings() throws Exception {
        String channel = channel();
        var draft = versions.create(new AdminAppVersionRequest("ANDROID", channel, 1, "1.1", 1, true, "已填写的正式更新说明", null));
        var task = uploads.create(request(channel, draft.id()));
        callback(result(task.id(), "READY"));
        var attached = uploads.get(task.id()).version();
        assertEquals(draft.id(), attached.id()); assertEquals("已填写的正式更新说明", attached.updateLog());
        assertTrue(attached.forceUpdate()); assertEquals(1, attached.minSupportedVersionCode());
        versions.publish(draft.id());
        assertThrows(BusinessException.class, () -> uploads.create(request(channel, draft.id())));
    }

    @Test void invalidSignatureAndChangedObjectLeaveNoPublishableVersion() throws Exception {
        String channel = channel(); var task = uploads.create(request(channel, null));
        byte[] body = result(task.id(), "READY");
        assertThrows(BusinessException.class, () -> uploads.callback(String.valueOf(Instant.now().getEpochSecond()), "00".repeat(32), body));
        assertEquals("UPLOADING", uploads.get(task.id()).status());
        when(oss.releaseObject(anyString())).thenReturn(new OssBinaryStorage.ReleaseObject(apk.length, "different-etag"));
        assertThrows(BusinessException.class, () -> callback(body));
        when(oss.releaseObject(anyString())).thenReturn(new OssBinaryStorage.ReleaseObject(apk.length, "fixture-etag"));
        callback(result(task.id(), "FAILED"));
        assertEquals("FAILED", uploads.get(task.id()).status());
        assertFalse(versions.list("ANDROID", null).stream().anyMatch(v -> channel.equals(v.channel())));
    }

    @Test void lateCompletionDoesNotOverwriteReadyAndCancellationIgnoresLateCallback() throws Exception {
        var task = uploads.create(request(channel(), null));
        doAnswer(invocation -> { callback(result(task.id(), "READY")); return null; })
                .when(oss).completeReleaseUpload(anyString(), anyString(), anyLong(), anyLong());
        assertEquals("READY", uploads.complete(task.id()).status());
        var cancelled = uploads.create(request(channel(), null));
        uploads.cancel(cancelled.id()); callback(result(cancelled.id(), "READY"));
        assertEquals("CANCELLED", uploads.get(cancelled.id()).status());
        assertNull(uploads.get(cancelled.id()).version());
    }

    @Test void incompletePartsAndExpiredCallbacksAreRejected() throws Exception {
        var task = uploads.create(request(channel(), null));
        doThrow(new IllegalArgumentException("安装包分片尚未全部上传")).when(oss)
                .completeReleaseUpload(anyString(), anyString(), anyLong(), anyLong());
        assertThrows(BusinessException.class, () -> uploads.complete(task.id()));
        assertEquals("UPLOADING", uploads.get(task.id()).status());
        byte[] body = result(task.id(), "READY");
        String stale = String.valueOf(Instant.now().minusSeconds(1000).getEpochSecond());
        assertThrows(BusinessException.class, () -> uploads.callback(stale, sign(stale, body), body));
    }

    @Test void adminOnlyAndCallbackRequiresHmacWithoutUserSession() throws Exception {
        String user = login("requester"), admin = login("admin");
        String body = json.writeValueAsString(request(channel(), null));
        mvc.perform(post("/api/admin/app-versions/uploads").header("Authorization", "Bearer " + user)
                .contentType("application/json").content(body)).andExpect(status().isForbidden());
        mvc.perform(post("/api/admin/app-versions/uploads").header("Authorization", "Bearer " + admin)
                .contentType("application/json").content(body)).andExpect(status().isOk())
                .andExpect(jsonPath("$.data.status").value("UPLOADING"));
        mvc.perform(post("/api/public/app-version/uploads/callback").contentType("application/json").content("{}"))
                .andExpect(status().isUnauthorized());
        mvc.perform(post("/api/admin/app-versions/uploads").header("Authorization", "Bearer " + admin)
                .contentType("application/json").content("{\"fileName\":\"x.apk\",\"fileSize\":314572801}"))
                .andExpect(status().isBadRequest());
    }

    @Test void deletedVersionCanBeUploadedAgainRepeatedlyWithoutHiddenUniqueConflicts() throws Exception {
        String channel = channel();
        var ids = new HashSet<Long>();
        for (int cycle = 0; cycle < 3; cycle++) {
            var task = uploads.create(request(channel, null));
            assertEquals("VERIFYING", uploads.complete(task.id()).status());
            callback(result(task.id(), "READY"));
            var ready = uploads.get(task.id());
            assertEquals("READY", ready.status(), ready.errorMessage());
            assertNotNull(ready.version());
            assertTrue(ids.add(ready.version().id()), "Each reupload after deletion creates a new draft");
            assertEquals(1, versions.list("ANDROID", null).stream().filter(v -> channel.equals(v.channel())).count());
            versions.delete(ready.version().id());
            assertFalse(versions.list("ANDROID", null).stream().anyMatch(v -> channel.equals(v.channel())));
            // A duplicate callback for the old task must not recreate its deleted version.
            callback(result(task.id(), "READY"));
            assertFalse(versions.list("ANDROID", null).stream().anyMatch(v -> channel.equals(v.channel())));
        }
    }

    @Test void activeVersionRemainsUniqueWhileDeletedHistoryDoesNotBlockManualDrafts() {
        String channel = channel();
        var request = new AdminAppVersionRequest("ANDROID", channel, 1, "1.1", 0, false, "原草稿说明", null);
        var original = versions.create(request);
        assertThrows(BusinessException.class, () -> versions.create(request));
        assertEquals("原草稿说明", versions.get(original.id()).updateLog());
        versions.delete(original.id());
        var second = versions.create(request);
        assertNotEquals(original.id(), second.id());
        assertThrows(BusinessException.class, () -> versions.create(request));
        versions.delete(second.id());
        var third = versions.create(request);
        assertNotEquals(second.id(), third.id());
        assertEquals(1, versions.list("ANDROID", null).stream().filter(v -> channel.equals(v.channel())).count());
    }

    private AppPackageUploadRequest request(String channel, Long id) { return new AppPackageUploadRequest("release.apk", (long) apk.length, channel, id); }
    private byte[] result(String id, String status) throws Exception {
        var metadata = versions.inspectPackage("fixture.apk", new ByteArrayInputStream(apk), apk.length);
        return json.writeValueAsBytes(new AppPackageVerificationResult(id, "fixture-bucket", AppPackageUploadService.PREFIX + id + "/package.apk",
                "fixture-etag", apk.length, status, HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(apk)), metadata, null));
    }
    private void callback(byte[] body) throws Exception {
        String timestamp = String.valueOf(Instant.now().getEpochSecond()); uploads.callback(timestamp, sign(timestamp, body), body);
    }
    private String sign(String timestamp, byte[] body) throws Exception {
        var mac = Mac.getInstance("HmacSHA256"); mac.init(new SecretKeySpec(SECRET.getBytes(StandardCharsets.UTF_8), "HmacSHA256"));
        mac.update((timestamp + "\n").getBytes(StandardCharsets.UTF_8)); return HexFormat.of().formatHex(mac.doFinal(body));
    }
    private String login(String user) throws Exception {
        var response = mvc.perform(post("/api/common/auth/login").contentType("application/json")
                .content("{\"username\":\"" + user + "\",\"password\":\"DevOnly123!\"}"))
                .andExpect(status().isOk()).andReturn().getResponse();
        return json.readTree(response.getContentAsString()).path("data").path("accessToken").asText();
    }
    private String channel() { return "DIRECT_" + UUID.randomUUID().toString().substring(0, 8).toUpperCase(Locale.ROOT); }
}
