package com.studenthub.modules.jwquery;

import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.junit.jupiter.api.Assertions.*;

@SpringBootTest(properties="spring.datasource.url=jdbc:h2:mem:jwrouteprobe;MODE=MySQL;DB_CLOSE_DELAY=-1")
@AutoConfigureMockMvc @ActiveProfiles("test")
class JwReadRouteProbeTest {
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @Test void observeSameFourAuthenticatedQueriesWithoutSchoolSession() throws Exception {
        var login=mvc.perform(post("/api/common/auth/login").contentType("application/json")
                .content("{\"username\":\"requester\",\"password\":\"DevOnly123!\"}"))
                .andReturn().getResponse();
        assertEquals(200,login.getStatus());
        String token=json.readTree(login.getContentAsString()).path("data").path("accessToken").asText();
        for(String path:new String[]{"/api/app/exams/filters","/api/app/exams","/api/app/classrooms/filters","/api/app/classrooms/empty?week=9&weekday=5&sections=1-2"}) {
            var r=mvc.perform(get(path).header("Authorization","Bearer "+token)).andReturn().getResponse();
            String code=json.readTree(r.getContentAsString()).path("code").asText();
            System.out.println("ROUTE_PROBE "+path+" HTTP="+r.getStatus()+" CODE="+code);
            assertTrue(r.getStatus()==404 || r.getStatus()==401);
        }
    }
}
