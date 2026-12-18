package com.studenthub.modules.pdm;

import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;
import static org.junit.jupiter.api.Assertions.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;

/** Same authenticated inputs before implementation, after implementation and after rollback. */
@SpringBootTest(properties="spring.datasource.url=jdbc:h2:mem:pdmprobe;MODE=MySQL;DB_CLOSE_DELAY=-1")
@AutoConfigureMockMvc @ActiveProfiles("test")
class PdmRouteProbeTest {
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @Test void observeConnectionAndDisplayWithoutImportedCredentials() throws Exception {
        var login=mvc.perform(post("/api/common/auth/login").contentType("application/json")
                .content("{\"username\":\"requester\",\"password\":\"DevOnly123!\"}"))
                .andReturn().getResponse();
        assertEquals(200,login.getStatus());
        String token=json.readTree(login.getContentAsString()).path("data").path("accessToken").asText();
        for(String path:new String[]{"/api/app/pdm/connection","/api/app/pdm/overview","/api/app/pdm/todos","/api/app/pdm/notifications"}) {
            var r=mvc.perform(get(path).header("Authorization","Bearer "+token)).andReturn().getResponse();
            var body=json.readTree(r.getContentAsString());
            System.out.println("PDM_PROBE "+path+" HTTP="+r.getStatus()+" CODE="+body.path("code").asText()+" STATE="+body.path("data").path("status").asText("-"));
            assertTrue(r.getStatus()==404||r.getStatus()==200||r.getStatus()==409);
        }
    }
}
