package com.studenthub.modules.jwquery;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.studenthub.modules.jwauth.entity.JwBindingEntity;
import com.studenthub.modules.jwauth.mapper.JwBindingMapper;
import com.studenthub.modules.jwauth.security.JwSessionStore;
import com.sun.net.httpserver.HttpServer;
import org.junit.jupiter.api.*;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.time.*;
import java.util.*;
import static org.junit.jupiter.api.Assertions.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest(properties={"spring.datasource.url=jdbc:h2:mem:jwreadintegration;MODE=MySQL;DB_CLOSE_DELAY=-1","studenthub.jw.schedule-sync-enabled=false"})
@AutoConfigureMockMvc @ActiveProfiles("test")
class JwReadQueryIntegrationTest {
    static HttpServer school; static volatile String mode="OK",lastForm="";
    static final List<String> paths=List.of("/api/app/exams/filters","/api/app/exams","/api/app/classrooms/filters","/api/app/classrooms/empty?week=9&weekday=5&sections=1-2");
    @DynamicPropertySource static void upstream(DynamicPropertyRegistry properties) throws Exception {
        school=HttpServer.create(new InetSocketAddress("127.0.0.1",0),0);
        school.createContext("/",x->{
            String form=new String(x.getRequestBody().readAllBytes(),StandardCharsets.UTF_8);lastForm=form;
            int status=200;String body;
            if(mode.equals("FAIL")){status=500;body="error";}
            else if(mode.equals("EXPIRED")){status=302;body="expired";x.getResponseHeaders().set("Location","/login");}
            else if(x.getRequestURI().getPath().contains("getDropLists")){
                String name=Arrays.stream(form.split("&")).filter(s->s.startsWith("comboBoxName=")).map(s->URLDecoder.decode(s.substring(13),StandardCharsets.UTF_8)).findFirst().orElse("");
                body=switch(name) {
                    case "Ms_COMMON_FBXNXQ" -> "[{\"code\":\"20260\",\"name\":\"第一学期\"}]";
                    case "Ms_KBBP_FBXQLLJXAP" -> "[{\"code\":\"2026,0\",\"name\":\"第一学期\"}]";
                    case "Ms_KSSW_FBKSLC" -> "[{\"code\":\"1\",\"name\":\"开学补考\"}]";
                    case "MsSchoolArea" -> "[{\"code\":\"01\",\"name\":\"安州\"}]";
                    case "MsBuildingHouseXQ" -> "[{\"code\":\"B1\",\"name\":\"一教\"}]";
                    case "MsCodeset" -> "[{\"code\":\"T1\",\"name\":\"普通教室\"}]";
                    default -> "{}";
                };
            } else {
                String fixture=x.getRequestURI().getPath().contains("ksapb_date")?"exams-empty-school.html":"classrooms-school.html";
                try(var in=JwReadQueryIntegrationTest.class.getResourceAsStream("/jwquery/"+fixture)){body=new String(Objects.requireNonNull(in).readAllBytes(),StandardCharsets.UTF_8);}
            }
            byte[] bytes=body.getBytes(StandardCharsets.UTF_8);x.getResponseHeaders().set("Content-Type","text/plain;charset=UTF-8");
            x.sendResponseHeaders(status,bytes.length);x.getResponseBody().write(bytes);x.close();
        });school.start();properties.add("studenthub.jw.jw-base-url",()->"http://127.0.0.1:"+school.getAddress().getPort());
    }
    @AfterAll static void stop(){school.stop(0);}
    @Autowired MockMvc mvc; @Autowired ObjectMapper json; @Autowired JwBindingMapper bindings; @Autowired JwSessionStore sessions;
    String token;
    @BeforeEach void setup() throws Exception {
        mode="OK";
        token=json.readTree(mvc.perform(post("/api/common/auth/login").contentType("application/json").content("{\"username\":\"requester\",\"password\":\"DevOnly123!\"}"))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString()).path("data").path("accessToken").asText();
        var b=bindings.findByUserId(1002L);
        if(b==null){b=new JwBindingEntity();b.setUserId(1002L);b.setSsoAccount("query-fixture");b.setLastAuthAt(LocalDateTime.now());b.setIdentityKind("STUDENT");b.setAuthStatus("AUTHENTICATED");b.setSessionExpiresAt(LocalDateTime.now().plusHours(1));bindings.insert(b);}
        else {b.setIdentityKind("STUDENT");b.setAuthStatus("AUTHENTICATED");b.setSessionExpiresAt(LocalDateTime.now().plusHours(1));bindings.updateById(b);}
        sessions.save(1002L,new JwSessionStore.JwSession("JSESSIONID=fixture-"+UUID.randomUUID(),"http://school/home"),Duration.ofHours(1));
    }
    @Test void allFourRoutesReturnParsedSchoolDataAndNeverExposeCookies() throws Exception {
        for(String path:paths){
            var response=mvc.perform(get(path).header("Authorization","Bearer "+token)).andExpect(status().isOk()).andReturn().getResponse();
            assertFalse(response.getContentAsString().contains("JSESSIONID"));
            System.out.println("QUERY_INTEGRATION "+path+" HTTP="+response.getStatus());
        }
        mvc.perform(get(paths.get(1)).header("Authorization","Bearer "+token)).andExpect(jsonPath("$.data.isEmpty").value(true)).andExpect(jsonPath("$.data.totalCount").value(0));
        mvc.perform(get(paths.get(3)).header("Authorization","Bearer "+token)).andExpect(jsonPath("$.data.upstreamTotal").value(121)).andExpect(jsonPath("$.data.total").value(105)).andExpect(jsonPath("$.data.rooms.length()").value(20));
        mvc.perform(get(paths.get(3)+"&includeNonClassrooms=true&page=2&pageSize=100").header("Authorization","Bearer "+token))
                .andExpect(jsonPath("$.data.total").value(121)).andExpect(jsonPath("$.data.rooms.length()").value(21));
        assertTrue(lastForm.contains("hidDJ=1%2C2"));assertTrue(lastForm.contains("selZ=5"));
    }
    @Test void requiresPlatformAuthenticationAndActiveSchoolSession() throws Exception {
        mvc.perform(get(paths.get(0))).andExpect(status().isUnauthorized());sessions.delete(1002L);
        for(String path:paths)mvc.perform(get(path).header("Authorization","Bearer "+token)).andExpect(status().isUnauthorized()).andExpect(jsonPath("$.code").value("JW_401_02"));
    }
    @Test void invalidInputsAre400AndTeacherIs403() throws Exception {
        for(String path:List.of("/api/app/classrooms/empty","/api/app/classrooms/empty?week=9&weekday=8","/api/app/classrooms/empty?week=bad&weekday=5","/api/app/classrooms/empty?week=9&weekday=5&includeNonClassrooms=bad","/api/app/classrooms/empty?week=9&weekday=5&sections=13","/api/app/exams?round=99","/api/app/classrooms/filters?campusId=invalid"))
            mvc.perform(get(path).header("Authorization","Bearer "+token)).andExpect(status().isBadRequest());
        var b=bindings.findByUserId(1002L);b.setIdentityKind("TEACHER");bindings.updateById(b);
        mvc.perform(get(paths.get(0)).header("Authorization","Bearer "+token)).andExpect(status().isForbidden());
    }
    @Test void upstreamFailureIs502AndKeepsSchoolSession() throws Exception {
        mode="FAIL";mvc.perform(get(paths.get(0)).header("Authorization","Bearer "+token)).andExpect(status().isBadGateway()).andExpect(jsonPath("$.code").value("JW_502_01"));
        assertEquals("AUTHENTICATED",bindings.findByUserId(1002L).getAuthStatus());assertTrue(sessions.find(1002L).isPresent());
    }
    @Test void upstreamLoginRedirectMarksBindingExpired() throws Exception {
        mode="EXPIRED";mvc.perform(get(paths.get(0)).header("Authorization","Bearer "+token)).andExpect(status().isUnauthorized()).andExpect(jsonPath("$.code").value("JW_401_02"));
        assertEquals("EXPIRED",bindings.findByUserId(1002L).getAuthStatus());assertTrue(sessions.find(1002L).isEmpty());
    }
}
