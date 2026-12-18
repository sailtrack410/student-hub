package com.studenthub.modules.pdm;

import com.fasterxml.jackson.databind.*;
import org.junit.jupiter.api.*;
import org.junit.jupiter.api.condition.EnabledIfSystemProperty;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import java.nio.file.*;
import java.util.*;
import static org.junit.jupiter.api.Assertions.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;

/** Opt-in real school calls, isolated H2. Never logs full MockMvc request or response on failure. */
@SpringBootTest(properties={"spring.datasource.url=jdbc:h2:mem:pdmlive;MODE=MySQL;DB_CLOSE_DELAY=-1", "studenthub.jw.schedule-sync-enabled=false"})
@AutoConfigureMockMvc(print=org.springframework.boot.test.autoconfigure.web.servlet.MockMvcPrint.NONE) @ActiveProfiles("test")
@EnabledIfSystemProperty(named="pdm.live.url-file",matches=".+")
class PdmLiveIntegrationTest {
    @Autowired MockMvc mvc; @Autowired ObjectMapper json;
    String token;
    JsonNode call(String label,MockHttpServletRequestBuilder request,int expected) throws Exception {
        var response=mvc.perform(request).andReturn().getResponse();
        var body=json.readTree(response.getContentAsString());
        System.out.println("PDM_LIVE "+label+" HTTP="+response.getStatus()+" CODE="+body.path("code").asText());
        assertEquals(expected,response.getStatus(),label+" HTTP status");assertEquals("OK",body.path("code").asText(),label+" business code");
        return body.path("data");
    }
    JsonNode get(String label,String path) throws Exception {return call(label,org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get("/api/app/pdm"+path).header("Authorization","Bearer "+token),200);}
    @Test void importAndReadRealDisplayData() throws Exception {
        var login=call("platform-login",post("/api/common/auth/login").contentType("application/json").content("{\"username\":\"requester\",\"password\":\"DevOnly123!\"}"),200);
        token=login.path("accessToken").asText();
        String url=Files.readString(Path.of(System.getProperty("pdm.live.url-file"))).trim();
        var imported=call("import",post("/api/app/pdm/import").header("Authorization","Bearer "+token).contentType("application/json").content(json.writeValueAsString(Map.of("url",url))),200);
        assertEquals("CONNECTED",imported.path("status").asText());assertFalse(imported.path("identityVerified").asBoolean());
        System.out.println("PDM_LIVE import state=CONNECTED identityVerified=false expiryKnown="+!imported.path("expiresAt").isNull());
        var overview=get("overview","/overview");
        System.out.println("PDM_LIVE overview pending="+overview.at("/content/todos/pendingCount").asInt()+" unread="+overview.at("/content/notifications/unreadCount").asInt()+" hasMentor="+!overview.at("/content/mentor").isNull());
        get("todos","/todos");var notices=get("notifications","/notifications");
        if(!notices.at("/content/items").isEmpty()) {
            String id=notices.at("/content/items/0/id").asText();get("notice-detail","/notifications/"+id);
            int before=notices.at("/content/unreadCount").asInt();boolean wasRead=notices.at("/content/items/0/read").asBoolean();
            call("notice-local-read",post("/api/app/pdm/notifications/"+id+"/read").header("Authorization","Bearer "+token),200);
            int after=get("notice-after-read","/notifications").at("/content/unreadCount").asInt();assertEquals(before-(wasRead?0:1),after);
            assertEquals(overview.at("/content/todos/pendingCount").asInt(),get("todos-after-read","/todos").at("/content/pendingCount").asInt());
            System.out.println("PDM_LIVE localUnread="+before+"->"+after+" todoCountUnchanged=true upstreamWrite=false");
        }
        var week=get("week-records","/records?period=WEEK");
        if(!week.at("/content/items").isEmpty()) {
            String id=week.at("/content/items/0/id").asText();
            get("week-plan-detail","/records/"+id+"?period=WEEK&kind=PLAN");get("week-summary-detail","/records/"+id+"?period=WEEK&kind=SUMMARY");
        }
        get("month-records","/records?period=MONTH");get("day-records","/records?period=DAY");
        get("term-options","/term-options");get("term-goal","/term-goal");get("achievements","/achievements");
        call("sync",post("/api/app/pdm/sync").header("Authorization","Bearer "+token),200);
        call("disconnect",delete("/api/app/pdm/connection").header("Authorization","Bearer "+token),200);
        assertEquals("DISCONNECTED",get("connection-after-disconnect","/connection").path("status").asText());
    }
}
