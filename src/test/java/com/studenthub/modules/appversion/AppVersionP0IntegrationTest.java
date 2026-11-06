package com.studenthub.modules.appversion;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.studenthub.exception.BusinessException;
import com.studenthub.modules.appversion.controller.dto.AdminAppVersionRequest;
import com.studenthub.modules.appversion.controller.dto.AppVersionMetadataRequest;
import com.studenthub.modules.appversion.service.AppVersionService;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;

import java.io.ByteArrayInputStream;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@ActiveProfiles("test")
class AppVersionP0IntegrationTest {
    @Autowired AppVersionService service;
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @Test
    void inspectionReadsSignedManifestAndRejectsFakeZipAndTamperedApk() {
        byte[] apk = ApkFixtures.read("v1");
        var metadata = service.inspectPackage("x.apk", new ByteArrayInputStream(apk), apk.length);
        assertEquals("com.studenthub.fixture", metadata.packageName());
        assertEquals(1, metadata.versionCode());
        assertEquals("1.1", metadata.versionName());
        assertTrue(metadata.signerSha256().matches("[0-9a-f]{64}"));
        byte[] fake = new byte[]{'P', 'K', 3, 4, 0, 0};
        assertThrows(BusinessException.class, () -> service.inspectPackage("x.apk", new ByteArrayInputStream(fake), fake.length));
        apk[100] ^= 1;
        assertThrows(BusinessException.class, () -> service.inspectPackage("x.apk", new ByteArrayInputStream(apk), apk.length));
    }

    @Test
    void uploadedManifestCannotDriftThroughUploadOrDraftEdit() {
        String channel = channel();
        long id = draft(channel, 1);
        upload(id, "v1");
        var original = version(id);
        assertEquals(1, original.packageMetadata().versionCode());
        assertThrows(BusinessException.class, () -> upload(id, "v2"));
        assertEquals(original.packageSha256(), version(id).packageSha256());
        assertThrows(BusinessException.class, () -> service.update(id, payload(channel, 2)));
        assertEquals(1, version(id).versionCode());
        assertThrows(BusinessException.class, () -> service.create(new AdminAppVersionRequest(
                "ANDROID", channel(), 1, "1.1", 2, false, "", null)));
    }

    @Test
    void singleUploadCreatesCompleteDraftAndRetryPreservesExistingNotes() {
        String channel = channel();
        byte[] apk = ApkFixtures.read("v1");
        var saved = service.createFromApk(channel, "release.apk", new ByteArrayInputStream(apk), apk.length);
        assertTrue(saved.hasPackage());
        assertEquals("DRAFT", saved.status());
        assertEquals("com.studenthub.fixture", saved.packageMetadata().packageName());
        service.updateMetadata(saved.id(), new AppVersionMetadataRequest("用户已经填写的说明", true, 1));
        var retry = service.createFromApk(channel, "release.apk", new ByteArrayInputStream(apk), apk.length);
        assertEquals(saved.id(), retry.id());
        assertEquals(saved.packageSha256(), retry.packageSha256());
        assertEquals("用户已经填写的说明", retry.updateLog());
        assertTrue(retry.forceUpdate());
        assertEquals(1, service.list("ANDROID", null).stream().filter(v -> channel.equals(v.channel())).count());
        service.publish(saved.id());
        assertThrows(BusinessException.class, () -> service.createFromApk(channel, "release.apk", new ByteArrayInputStream(apk), apk.length));
    }

    @Test
    void singleUploadRepairsIncompleteDraftWithoutReplacingReleaseSettings() {
        String channel = channel();
        long id = draft(channel, 1);
        service.updateMetadata(id, new AppVersionMetadataRequest("保留未完成上传的草稿说明", true, 1));
        byte[] apk = ApkFixtures.read("v1");
        var saved = service.createFromApk(channel, "release.apk", new ByteArrayInputStream(apk), apk.length);
        assertEquals(id, saved.id());
        assertTrue(saved.hasPackage());
        assertEquals("保留未完成上传的草稿说明", saved.updateLog());
        assertTrue(saved.forceUpdate());
        byte[] invalid = new byte[]{'P', 'K', 3, 4, 0};
        String empty = channel();
        assertThrows(BusinessException.class, () -> service.createFromApk(empty, "broken.apk", new ByteArrayInputStream(invalid), invalid.length));
        assertFalse(service.list("ANDROID", null).stream().anyMatch(v -> empty.equals(v.channel())));
    }

    @Test
    void signatureMismatchIsCheckedAgainAtPublishAndDoesNotOfflineCurrentRelease() {
        String channel = channel();
        long first = draft(channel, 1), next = draft(channel, 2);
        upload(first, "v1"); upload(next, "v2-other-signer");
        service.publish(first);
        assertThrows(BusinessException.class, () -> service.publish(next));
        assertEquals("PUBLISHED", version(first).status());
        assertEquals("DRAFT", version(next).status());
        assertThrows(BusinessException.class, () -> upload(next, "v2-other-signer"));
        upload(next, "v2"); service.publish(next);
        assertEquals("PUBLISHED", version(next).status());
    }

    @Test
    void publishedMetadataChangesImmediatelyAndOldReleaseCanBeRestored() throws Exception {
        String channel = channel(), token = login("admin");
        long first = draft(channel, 1), next = draft(channel, 2);
        upload(first, "v1"); upload(next, "v2"); service.publish(first); service.publish(next);
        String sha = version(next).packageSha256();
        mvc.perform(post("/api/admin/app-versions/" + next + "/metadata")
                        .header("Authorization", "Bearer " + token).contentType(MediaType.APPLICATION_JSON)
                        .content("{\"updateLog\":\"修正说明\",\"forceUpdate\":true,\"minSupportedVersionCode\":1}"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.status").value("PUBLISHED"));
        mvc.perform(get("/api/public/app-version/latest").param("platform", "ANDROID").param("channel", channel).param("versionCode", "1"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.latest.updateLog").value("修正说明"))
                .andExpect(jsonPath("$.data.forceUpdate").value(true));
        assertEquals(sha, version(next).packageSha256());
        assertThrows(BusinessException.class, () -> service.update(next, payload(channel, 2)));
        assertThrows(BusinessException.class, () -> service.updateMetadata(next, new AppVersionMetadataRequest("", false, 3)));
        service.updateMetadata(next, new AppVersionMetadataRequest(null, false, 0));
        assertEquals("", version(next).updateLog());
        mvc.perform(post("/api/admin/app-versions/" + first + "/publish").header("Authorization", "Bearer " + token))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.status").value("PUBLISHED"));
        assertEquals("OFFLINE", version(next).status());
        mvc.perform(get("/api/public/app-version/latest/package").param("channel", channel))
                .andExpect(status().isOk()).andExpect(content().bytes(ApkFixtures.read("v1")));
        assertFalse(service.check("ANDROID", channel, 2).hasUpdate(), "恢复旧版不应要求高版本客户端降级");
    }

    @Test
    void inspectionAndMetadataRequireAdminAndValidateFields() throws Exception {
        String user = login("requester"), admin = login("admin");
        byte[] apk = ApkFixtures.read("v1");
        mvc.perform(post("/api/admin/app-versions/from-apk").param("fileName", "x.apk")
                        .contentType(MediaType.APPLICATION_OCTET_STREAM).content(apk).header("Authorization", "Bearer " + user))
                .andExpect(status().isForbidden());
        mvc.perform(post("/api/admin/app-versions/from-apk").param("fileName", "x.apk").param("channel", channel())
                        .contentType(MediaType.APPLICATION_OCTET_STREAM).content(apk).header("Authorization", "Bearer " + admin))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.hasPackage").value(true))
                .andExpect(jsonPath("$.data.packageMetadata.packageName").value("com.studenthub.fixture"));
        mvc.perform(post("/api/admin/app-versions/package-inspection").param("fileName", "x.apk")
                        .contentType(MediaType.APPLICATION_OCTET_STREAM).content(apk).header("Authorization", "Bearer " + user))
                .andExpect(status().isForbidden());
        mvc.perform(post("/api/admin/app-versions/package-inspection").param("fileName", "x.apk")
                        .contentType(MediaType.APPLICATION_OCTET_STREAM).content(apk).header("Authorization", "Bearer " + admin))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.packageName").value("com.studenthub.fixture"));
        long id = draft(channel(), 1);
        mvc.perform(post("/api/admin/app-versions/" + id + "/metadata").header("Authorization", "Bearer " + user)
                .contentType(MediaType.APPLICATION_JSON).content("{\"forceUpdate\":false,\"minSupportedVersionCode\":0}"))
                .andExpect(status().isForbidden());
        mvc.perform(post("/api/admin/app-versions/" + id + "/metadata").header("Authorization", "Bearer " + admin)
                .contentType(MediaType.APPLICATION_JSON).content("{\"minSupportedVersionCode\":0}"))
                .andExpect(status().isBadRequest());
    }

    private String login(String username) throws Exception {
        var result = mvc.perform(post("/api/common/auth/login").contentType(MediaType.APPLICATION_JSON)
                .content("{\"username\":\"" + username + "\",\"password\":\"DevOnly123!\"}"))
                .andExpect(status().isOk()).andReturn();
        return json.readTree(result.getResponse().getContentAsString()).path("data").path("accessToken").asText();
    }
    private long draft(String channel, int code) { return service.create(payload(channel, code)).id(); }
    private AdminAppVersionRequest payload(String channel, int code) {
        return new AdminAppVersionRequest("ANDROID", channel, code, "1." + code, 0, false, "", null);
    }
    private com.studenthub.modules.appversion.controller.dto.AppVersionResponse version(long id) {
        return service.list("ANDROID", null).stream().filter(v -> v.id().equals(id)).findFirst().orElseThrow();
    }
    private void upload(long id, String fixture) {
        byte[] bytes = ApkFixtures.read(fixture);
        service.uploadPackage(id, "x.apk", new ByteArrayInputStream(bytes), bytes.length);
    }
    private static String channel() { return "P0_" + UUID.randomUUID().toString().substring(0, 8).toUpperCase(); }
}
