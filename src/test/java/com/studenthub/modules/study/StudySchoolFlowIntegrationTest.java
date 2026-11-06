package com.studenthub.modules.study;

import com.fasterxml.jackson.databind.JsonNode;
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
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.time.*;
import java.util.*;
import java.util.concurrent.atomic.AtomicReference;
import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;

/** Real HTTP school adapters + real H2/Flyway persistence + platform auth + all chain endpoints. */
@SpringBootTest(properties={"spring.datasource.url=jdbc:h2:mem:studyschool;MODE=MySQL;DB_CLOSE_DELAY=-1","studenthub.jw.schedule-sync-enabled=false"})
@AutoConfigureMockMvc @ActiveProfiles("test")
class StudySchoolFlowIntegrationTest {
    static HttpServer school;
    static volatile String lastRoomForm="";
    @DynamicPropertySource static void upstream(DynamicPropertyRegistry properties) throws Exception {
        school=HttpServer.create(new InetSocketAddress("127.0.0.1",0),0);
        school.createContext("/",x->{
            String form=new String(x.getRequestBody().readAllBytes(),StandardCharsets.UTF_8),path=x.getRequestURI().getPath();
            String body;
            if(path.contains("getDropLists")) {
                String name=Arrays.stream(form.split("&")).filter(s->s.startsWith("comboBoxName=")).map(s->URLDecoder.decode(s.substring(13),StandardCharsets.UTF_8)).findFirst().orElse("");
                body=switch(name) {
                    case "Ms_COMMON_FBXNXQ" -> "[{\"code\":\"20260\",\"name\":\"第一学期\"}]";
                    case "Ms_KBBP_FBXQLLJXAP" -> "[{\"code\":\"2026,0\",\"name\":\"第一学期\"}]";
                    case "Ms_KSSW_FBKSLC" -> "[{\"code\":\"1\",\"name\":\"期末考试\"}]";
                    case "MsSchoolArea" -> "[{\"code\":\"01\",\"name\":\"安州\"}]";
                    case "MsBuildingHouseXQ" -> "[{\"code\":\"B1\",\"name\":\"一教\"}]";
                    case "MsCodeset" -> "[{\"code\":\"T1\",\"name\":\"普通教室\"}]";
                    default -> "[]";
                };
            } else if(path.contains("ksapb_date")) {
                body="<html><h1>考试安排表</h1><table><tr><th>课程编号</th><th>课程名称</th><th>考试日期</th><th>考试时间</th><th>考试地点</th><th>座位号</th><th>考试类型</th></tr><tr><td>C01</td><td>高等数学</td><td>2026-11-12</td><td>14:00-16:00</td><td>一教101</td><td>027</td><td>考试</td></tr></table></html>";
            } else {
                lastRoomForm=form;
                try(var in=StudySchoolFlowIntegrationTest.class.getResourceAsStream("/jwquery/classrooms-school.html")){body=new String(Objects.requireNonNull(in).readAllBytes(),StandardCharsets.UTF_8);}
            }
            byte[] bytes=body.getBytes(StandardCharsets.UTF_8);x.getResponseHeaders().set("Content-Type","text/plain;charset=UTF-8");x.sendResponseHeaders(200,bytes.length);x.getResponseBody().write(bytes);x.close();
        });school.start();properties.add("studenthub.jw.jw-base-url",()->"http://127.0.0.1:"+school.getAddress().getPort());
    }
    @AfterAll static void stop(){if(school!=null)school.stop(0);}
    @Autowired MockMvc mvc; @Autowired ObjectMapper json; @Autowired JwBindingMapper bindings; @Autowired JwSessionStore sessions;
    @MockitoBean(name="studyClock") Clock clock;
    AtomicReference<Instant> now=new AtomicReference<>(Instant.parse("2026-11-07T02:00:00Z"));String token;
    final List<Map<String,Object>> evidence=new ArrayList<>();
    private JsonNode call(MockHttpServletRequestBuilder request, Object body) throws Exception {
        if(body!=null)request.contentType("application/json").content(json.writeValueAsString(body));
        var response=mvc.perform(request.header("Authorization","Bearer "+token)).andReturn().getResponse();
        assertEquals(200,response.getStatus(),response.getContentAsString());
        evidence.add(Map.of("method",request.buildRequest(new org.springframework.mock.web.MockServletContext()).getMethod(),"path",request.buildRequest(new org.springframework.mock.web.MockServletContext()).getRequestURI(),"status",response.getStatus(),"response",json.readTree(response.getContentAsString())));
        return json.readTree(response.getContentAsString()).path("data");
    }
    @Test void fullChainUsesRealSchoolTransportAndPersistsReview() throws Exception {
        when(clock.instant()).thenAnswer(i->now.get());when(clock.withZone(any())).thenAnswer(i->Clock.fixed(now.get(),i.getArgument(0)));
        var login=mvc.perform(post("/api/common/auth/login").contentType("application/json").content("{\"username\":\"requester\",\"password\":\"DevOnly123!\"}")).andReturn().getResponse();
        assertEquals(200,login.getStatus());token=json.readTree(login.getContentAsString()).path("data").path("accessToken").asText();
        var binding=new JwBindingEntity();binding.setUserId(1002L);binding.setSsoAccount("school-chain-fixture");binding.setIdentityKind("STUDENT");binding.setAuthStatus("AUTHENTICATED");binding.setLastAuthAt(LocalDateTime.now());binding.setSessionExpiresAt(LocalDateTime.now().plusHours(1));bindings.insert(binding);
        sessions.save(1002L,new JwSessionStore.JwSession("JSESSIONID=study-fixture","http://fixture/home"),Duration.ofHours(1));
        var exam=call(get("/api/app/study/exams?semesterCode=20260&round=1"),null).path("exams").get(0);
        assertEquals("高等数学",exam.path("courseName").asText());assertEquals("027",exam.path("seatNo").asText());
        String plan=call(post("/api/app/study/plans"),Map.of("clientRequestId","school-plan","examId",exam.path("id").asText(),"title","数学复习","targetScore",85)).path("plan").path("id").asText();
        String base="/api/app/study/plans/"+plan;
        String session=call(post(base+"/sessions"),Map.of("clientRequestId","school-session","schedule",Map.of("title","积分练习","date","2026-11-07","startTime","14:10","endTime","15:45","classroomSemesterCode","20260","campusId","01","teachingWeek",10,"sections","5-6"))).path("id").asText();
        var rooms=call(get(base+"/sessions/"+session+"/classrooms"),null);assertEquals(105,rooms.path("result").path("total").asInt());assertEquals(20,rooms.path("result").path("rooms").size());
        assertTrue(lastRoomForm.contains("txtZC=10"));assertTrue(lastRoomForm.contains("selZ=6"));assertTrue(lastRoomForm.contains("hidDJ=5%2C6"));assertTrue(lastRoomForm.contains("selXQ=01"));
        now.set(Instant.parse("2026-11-07T08:00:00Z"));call(put(base+"/sessions/"+session+"/state"),Map.of("expectedVersion",0,"state","COMPLETED","actualMinutes",90));
        now.set(Instant.parse("2026-11-12T08:00:00Z"));assertEquals(1,call(get("/api/app/study/todos"),null).path("total").asInt());
        call(put(base+"/review"),Map.of("expectedVersion",0,"summary","完成考试","weaknesses","计算速度慢","nextActions","每周练习","examEndedConfirmed",false));
        assertEquals("完成考试",call(get(base+"/review"),null).path("summary").asText());assertEquals(0,call(get("/api/app/study/todos"),null).path("total").asInt());
        assertEquals(100,call(get(base),null).path("plan").path("completionPercent").asInt());
        json.writerWithDefaultPrettyPrinter().writeValue(new java.io.File("target/study-school-chain-evidence.json"),evidence);
        System.out.println("STUDY_HTTP_CHAIN PASS school HTTP adapters + auth + Flyway DB + exam→plan→classrooms→completion→review");
    }
}
