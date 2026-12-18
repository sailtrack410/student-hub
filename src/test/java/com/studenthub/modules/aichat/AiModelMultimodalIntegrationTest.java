package com.studenthub.modules.aichat;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.studenthub.integration.ai.AiRuntimeConfig;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;

import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.stream.Collectors;
import java.util.stream.StreamSupport;

import static org.junit.jupiter.api.Assertions.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@SpringBootTest
@AutoConfigureMockMvc
@ActiveProfiles("test")
class AiModelMultimodalIntegrationTest {
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @Test
    void multipleFunctionsPersistFilterAndBindIndependently() throws Exception {
        String token = call("POST", "/api/common/auth/login", null,
                "{\"username\":\"admin\",\"password\":\"DevOnly123!\"}").path("accessToken").asText();
        Map<String, Long> originals = new LinkedHashMap<>();
        for (JsonNode def : call("GET", "/api/admin/ai/defaults", token, null)) {
            originals.put(def.path("typeCode").asText(), def.path("model").isNull() ? null
                    : def.path("model").path("modelId").asLong());
        }
        String name = "multimodal-" + UUID.randomUUID();
        long provider = call("POST", "/api/admin/ai/providers", token, json.writeValueAsString(Map.of(
                "providerCode", name, "providerName", "多模态配置验证", "baseUrl", "http://127.0.0.1:1/v1",
                "apiKey", "test-key"))).path("providerId").asLong();
        try {
            call("POST", "/api/admin/ai/providers/" + provider + "/models/import", token,
                    "{\"models\":[{\"providerModelId\":\"" + name + "\",\"modelType\":\"VISION\","
                            + "\"capabilities\":[\"stream\",\"tools\"],\"modelTypes\":[\"CHAT\",\"VISION\",\"ASR\"]}]}");
            JsonNode model = call("GET", "/api/admin/ai/models?keyword=" + name, token, null).get(0);
            long id = model.path("modelId").asLong();
            assertEquals(Set.of("CHAT", "VISION", "ASR"), types(model));
            assertEquals("VISION", model.path("modelType").asText());
            for (String type : Set.of("CHAT", "VISION", "ASR")) {
                assertEquals(id, call("GET", "/api/admin/ai/models?keyword=" + name + "&modelType=" + type, token, null)
                        .get(0).path("modelId").asLong());
                call("PUT", "/api/admin/ai/defaults", token, "{\"typeCode\":\"" + type + "\",\"modelId\":" + id + "}");
            }
            assertEquals(name, AiRuntimeConfig.current().chat().model());
            assertEquals(name, AiRuntimeConfig.current().vision().model());
            assertEquals(name, AiRuntimeConfig.current().asr().model());

            // Enabled-only updates must preserve the entire function set.
            call("PUT", "/api/admin/ai/models/" + id, token, "{\"enabled\":true}");
            assertEquals(Set.of("CHAT", "VISION", "ASR"), types(call("GET", "/api/admin/ai/models?keyword=" + name, token, null).get(0)));

            model = call("PUT", "/api/admin/ai/models/" + id, token,
                    "{\"modelTypes\":[\"VISION\",\"ASR\",\"TTS\"],\"enabled\":true}");
            assertEquals(Set.of("VISION", "ASR", "TTS"), types(model));
            assertTrue(model.path("capabilities").asText().contains("tools"));
            assertNull(AiRuntimeConfig.current().chat());
            assertEquals(name, AiRuntimeConfig.current().vision().model());
            assertEquals(name, AiRuntimeConfig.current().asr().model());
            call("PUT", "/api/admin/ai/defaults", token, "{\"typeCode\":\"TTS\",\"modelId\":" + id + "}");
            rejected("PUT", "/api/admin/ai/defaults", token, "{\"typeCode\":\"CHAT\",\"modelId\":" + id + "}");
            rejected("PUT", "/api/admin/ai/models/" + id, token, "{\"modelTypes\":[]}");
            rejected("PUT", "/api/admin/ai/models/" + id, token, "{\"modelTypes\":[\"UNKNOWN\"]}");
            rejected("POST", "/api/admin/ai/providers/" + provider + "/models/import", token,
                    "{\"models\":[{\"providerModelId\":\"invalid\",\"modelTypes\":[]}]}");

            // Old clients can still set a single type, without leaving stale function tags/defaults.
            call("PUT", "/api/admin/ai/models/" + id, token, "{\"modelType\":\"CHAT\"}");
            assertEquals(Set.of("CHAT"), types(call("GET", "/api/admin/ai/models?keyword=" + name, token, null).get(0)));
            assertNull(AiRuntimeConfig.current().vision());
            assertNull(AiRuntimeConfig.current().asr());
        } finally {
            call("DELETE", "/api/admin/ai/providers/" + provider, token, null);
            for (Map.Entry<String, Long> def : originals.entrySet()) {
                call("PUT", "/api/admin/ai/defaults", token,
                        "{\"typeCode\":\"" + def.getKey() + "\",\"modelId\":" + def.getValue() + "}");
            }
            call("POST", "/api/common/auth/logout", token, null);
        }
    }

    private Set<String> types(JsonNode model) {
        return StreamSupport.stream(model.path("modelTypes").spliterator(), false)
                .map(JsonNode::asText).collect(Collectors.toSet());
    }

    private JsonNode call(String method, String path, String token, String body) throws Exception {
        var request = request(org.springframework.http.HttpMethod.valueOf(method), path);
        if (token != null) request.header("Authorization", "Bearer " + token);
        if (body != null) request.contentType(MediaType.APPLICATION_JSON).content(body);
        var response = mvc.perform(request).andExpect(status().isOk()).andReturn().getResponse();
        JsonNode result = json.readTree(response.getContentAsString());
        assertTrue(result.path("success").asBoolean(), result.toString());
        return result.path("data");
    }

    private void rejected(String method, String path, String token, String body) throws Exception {
        mvc.perform(request(org.springframework.http.HttpMethod.valueOf(method), path)
                        .header("Authorization", "Bearer " + token).contentType(MediaType.APPLICATION_JSON).content(body))
                .andExpect(status().isBadRequest());
    }
}
