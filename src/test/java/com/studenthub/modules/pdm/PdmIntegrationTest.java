package com.studenthub.modules.pdm;

import com.fasterxml.jackson.databind.*;
import com.studenthub.modules.pdm.repository.PdmRepository;
import com.sun.net.httpserver.HttpServer;
import org.junit.jupiter.api.*;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.jdbc.core.JdbcTemplate;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicInteger;
import static org.junit.jupiter.api.Assertions.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest(properties={"spring.datasource.url=jdbc:h2:mem:pdmintegration;MODE=MySQL;DB_CLOSE_DELAY=-1", "studenthub.pdm.read-timeout-seconds=2", "studenthub.jw.schedule-sync-enabled=false"})
@AutoConfigureMockMvc @ActiveProfiles("test")
class PdmIntegrationTest {
    static final ObjectMapper JSON=new ObjectMapper();
    static HttpServer school;
    static volatile String mode="OK", mentorMode="OK", reviewMode="OK";
    static ExecutorService schoolWorkers;
    static final AtomicInteger calls=new AtomicInteger();
    static final List<String> queries=new CopyOnWriteArrayList<>();
    static String jwt(String who) {
        var encoder=Base64.getUrlEncoder().withoutPadding();
        return encoder.encodeToString("{\"alg\":\"HS256\",\"typ\":\"JWT\"}".getBytes(StandardCharsets.UTF_8))+"."
                +encoder.encodeToString(("{\"userId\":\"untrusted-client-claim\",\"fixture\":\""+who+"\"}").getBytes(StandardCharsets.UTF_8))+".fixtureSignature";
    }
    static final String TOKEN_A=jwt("A"),TOKEN_B=jwt("B");
    static String link(String token) { return "https://pdm.mycc.edu.cn/pdm/pdmui/student/mb/index.html?Authorization="+token+"#/home"; }
    @DynamicPropertySource static void upstream(DynamicPropertyRegistry properties) throws Exception {
        school=HttpServer.create(new InetSocketAddress("127.0.0.1",0),0);
        schoolWorkers=Executors.newCachedThreadPool(r->{var t=new Thread(r,"pdm-fixture");t.setDaemon(true);return t;});
        school.setExecutor(schoolWorkers);
        school.createContext("/",x->{
            calls.incrementAndGet();queries.add(x.getRequestURI().toString());
            String auth=x.getRequestHeaders().getFirst("Authorization");
            String path=x.getRequestURI().getPath();
            String selectedMode=mode.equals("OK") ? switch(path) {
                case "/pdmAdmin/user/getTutorInfo" -> mentorMode;
                case "/pdmAdmin/note/tutor/reviewList" -> reviewMode;
                default -> "OK";
            } : mode;
            if(selectedMode.equals("TIMEOUT")) {
                try { Thread.sleep(2600); } catch(InterruptedException e) { Thread.currentThread().interrupt(); }
            }
            String body;int status=200;
            if(selectedMode.equals("HTTP401")){status=401;body="{}";}
            else if(selectedMode.equals("EXPIRED")){body="{\"code\":401,\"msg\":\"secret must never be copied\",\"data\":null}";}
            else if(selectedMode.equals("REDIRECT")){status=302;x.getResponseHeaders().set("Location","http://127.0.0.1:1/leak");body="";}
            else if(selectedMode.equals("FAIL")){status=503;body="secret internal error";}
            else if(selectedMode.equals("MALFORMED")){body="<html>login</html>";}
            else if(selectedMode.equals("MISSING_CODE")){body="{\"data\":{}}";}
            else if(selectedMode.equals("OVERSIZED")){body="x".repeat(2*1024*1024+1);}
            else if(selectedMode.equals("BUSINESS_FAIL")){body="{\"code\":500,\"data\":null}";}
            else if(selectedMode.equals("NO_DATA")){body="{\"code\":200}";}
            else if(auth==null){body="{\"code\":401,\"data\":null}";}
            else {
                assertNull(x.getRequestHeaders().getFirst("Cookie"));assertEquals("GET",x.getRequestMethod());
                String account=auth.equals("Bearer "+TOKEN_B)?"school-B":"school-A";
                String data=switch(path) {
                    case "/pdmAdmin/user/getBaseInfo" -> "{\"userId\":\""+account+"\",\"studentNo\":\"student-"+account+"\",\"userName\":\"连接账号\",\"className\":\"测试班\",\"academicYear\":\"2026\",\"term\":\"0\",\"Authorization\":\""+TOKEN_A+"\"}";
                    case "/pdmAdmin/user/getTutorInfo" -> switch(selectedMode) {
                        case "NULL" -> "null";
                        case "EMPTY" -> "{}";
                        case "BLANK" -> "{\"tutorNo\":\" \",\"tutorName\":\"\",\"avatar\":null}";
                        case "PARTIAL" -> "{\"tutorName\":\"导师\"}";
                        case "WRONG_SHAPE" -> "[]";
                        default -> "{\"tutorNo\":\"tutor-A\",\"tutorName\":\"导师\"}";
                    };
                    case "/pdmAdmin/my/todoList" -> "{\"todoList\":[{\"id\":null,\"todoType\":\"96\",\"todoTitle\":null,\"todoDesc\":\"本学期目标待提交\",\"completedFlag\":null,\"dueDate\":null},{\"id\":null,\"todoType\":\"96\",\"todoDesc\":\"本学期目标待提交\"},{\"id\":\"completed\",\"todoType\":\"93\",\"todoDesc\":\"月目标\",\"completedFlag\":\"1\"}],\"noticeList\":[{\"id\":\"notice-A\",\"todoTitle\":\"学校公告\",\"todoDesc\":\"通知正文\",\"readState\":\"0\"},{\"id\":\"notice-B\",\"todoTitle\":\"已读公告\",\"readState\":\"1\"}]}";
                    case "/pdmAdmin/my/achievement" -> "{\"pdmCredit\":{\"required\":10,\"completed\":3,\"remaining\":7},\"second\":{},\"third\":{}}";
                    case "/pdmAdmin/note/list" -> null;
                    case "/pdmAdmin/note/queryPlanByDiaryId" -> "{\"id\":\"record-A\",\"startDate\":\"2026-06-22\",\"projectList\":[{\"planType\":\"1\",\"planContents\":[\"课程目标\"]}]}";
                    case "/pdmAdmin/note/detail" -> "{\"id\":\"record-A\",\"startDate\":\"2026-06-22\",\"finishRate\":0.9,\"summary\":\"总结\",\"recordDetails\":[],\"accessToken\":\""+TOKEN_A+"\",\"url\":\"https://pdm.mycc.edu.cn/?Authorization="+TOKEN_A+"\"}";
                    case "/pdmAdmin/note/tutor/reviewList" -> switch(selectedMode) {
                        case "NULL" -> "null";
                        case "EMPTY" -> "[]";
                        case "WRONG_SHAPE" -> "{}";
                        default -> "[{\"tutorName\":\"导师\",\"summary\":\"继续完成计划\",\"guideFlag\":\"1\"}]";
                    };
                    case "/pdmAdmin/term/goal/academicYearAndTerm" -> "[{\"academicYear\":\"2026\",\"termType\":\"0\"}]";
                    case "/pdmAdmin/term/goal/detail", "/pdmAdmin/common/myJob" -> "null";
                    case "/pdmAdmin/achievement/student/abilityStatistics", "/pdmAdmin/achievement/student/statistics" -> "[]";
                    case "/pdmAdmin/assessment/score/detail" -> "{\"overallScore\":80,\"dimensions\":[]}";
                    case "/pdmAdmin/common/myGraduation" -> "{\"reportStatus\":\"未提交\"}";
                    case "/pdmAdmin/my/cap/courses" -> "{\"assistantList\":[],\"foundingList\":[],\"experimentalClassList\":[]}";
                    default -> throw new AssertionError("Unexpected upstream path "+path);
                };
                body=data==null?"{\"code\":200,\"total\":1,\"rows\":[{\"id\":\"record-A\",\"startDate\":\"2026-06-22\",\"finishRate\":0.9,\"plans\":[]}]}":"{\"code\":200,\"data\":"+data+"}";
            }
            byte[] bytes=body.getBytes(StandardCharsets.UTF_8);x.getResponseHeaders().set("Content-Type","text/plain;charset=UTF-8");
            try{x.sendResponseHeaders(status,bytes.length);x.getResponseBody().write(bytes);}catch(java.io.IOException ignored){}finally{x.close();}
        });school.start();properties.add("studenthub.pdm.base-url",()->"http://127.0.0.1:"+school.getAddress().getPort());
    }
    @AfterAll static void stop(){school.stop(0);schoolWorkers.shutdownNow();}
    @Autowired MockMvc mvc;@Autowired ObjectMapper json;@Autowired JdbcTemplate jdbc;@Autowired PdmRepository repository;
    String appToken,otherToken;
    @BeforeEach void setup() throws Exception {
        mode="OK";mentorMode="OK";reviewMode="OK";queries.clear();calls.set(0);
        repository.disconnect(1002L);repository.disconnect(1001L);
        appToken=login("requester");otherToken=login("admin");
    }
    String login(String name) throws Exception {
        return json.readTree(mvc.perform(post("/api/common/auth/login").contentType("application/json").content("{\"username\":\""+name+"\",\"password\":\"DevOnly123!\"}"))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString()).path("data").path("accessToken").asText();
    }
    JsonNode importA() throws Exception { return importToken(TOKEN_A,false,200); }
    JsonNode importToken(String token,boolean replace,int expected) throws Exception {
        var r=mvc.perform(post("/api/app/pdm/import").header("Authorization","Bearer "+appToken).contentType("application/json")
                .content(json.writeValueAsString(Map.of("url",link(token),"replace",replace)))).andExpect(status().is(expected)).andReturn().getResponse();
        assertFalse(r.getContentAsString().contains(token));return json.readTree(r.getContentAsString());
    }
    JsonNode getData(String path) throws Exception {
        var response=mvc.perform(get("/api/app/pdm"+path).header("Authorization","Bearer "+appToken)).andExpect(status().isOk()).andReturn().getResponse();
        assertFalse(response.getContentAsString().contains(TOKEN_A));return json.readTree(response.getContentAsString()).path("data");
    }
    @Test void mentorFallbackProbe() throws Exception {
        importA();
        for(String scenario:List.of("NULL","EMPTY","FAIL")) {
            mentorMode=scenario;
            var response=mvc.perform(get("/api/app/pdm/overview?refresh=true").header("Authorization","Bearer "+appToken)).andReturn().getResponse();
            var body=json.readTree(response.getContentAsString());
            System.out.println("MENTOR_PROBE mode="+scenario+" HTTP="+response.getStatus()+" mentorStatus="+body.at("/data/content/mentorStatus").asText("MISSING")+" mentor="+body.at("/data/content/mentor")+" pending="+body.at("/data/content/todos/pendingCount").asText("MISSING"));
        }
        getData("/records?period=WEEK");reviewMode="FAIL";
        var response=mvc.perform(get("/api/app/pdm/records/record-A?period=WEEK&kind=SUMMARY").header("Authorization","Bearer "+appToken)).andReturn().getResponse();
        var body=json.readTree(response.getContentAsString());
        System.out.println("REVIEW_PROBE mode=FAIL HTTP="+response.getStatus()+" status="+body.at("/data/content/mentorReviewsStatus").asText("MISSING")+" detail="+body.at("/data/content/detail/id").asText("MISSING"));
    }
    @Test void unboundMentorKeepsEveryIndependentFeatureAndHistoricalReviews() throws Exception {
        importA();
        for(String state:List.of("NULL","EMPTY","BLANK")) {
            mentorMode=state;
            var overview=getData("/overview?refresh=true");
            assertEquals("UNBOUND",overview.at("/content/mentorStatus").asText());
            assertTrue(overview.at("/content/mentor").isNull());
            assertEquals("CONNECTED",overview.at("/content/connection/status").asText());
            assertEquals(1,overview.at("/content/todos/pendingCount").asInt());
            assertEquals(1,overview.at("/content/notifications/unreadCount").asInt());
            assertEquals(3,overview.at("/content/credits/pdmCredit/completed").asInt());
        }
        assertEquals(1,getData("/todos?refresh=true").at("/content/pendingCount").asInt());
        var notices=getData("/notifications?refresh=true");
        getData("/notifications/"+notices.at("/content/items/0/id").asText());
        getData("/term-options");getData("/term-goal");getData("/achievements");
        getData("/records?period=WEEK");
        var record=getData("/records/record-A?period=WEEK&kind=SUMMARY");
        assertEquals("AVAILABLE",record.at("/content/mentorReviewsStatus").asText());
        assertEquals(1,record.at("/content/mentorReviews").size());
    }
    @Test void mentorErrorsAreIndependentAndRefreshRecoversWithoutStaleMentor() throws Exception {
        importA();assertEquals("BOUND",getData("/overview").at("/content/mentorStatus").asText());
        for(String failure:List.of("FAIL","BUSINESS_FAIL","MALFORMED","MISSING_CODE","NO_DATA","WRONG_SHAPE","PARTIAL","TIMEOUT")) {
            mentorMode=failure;
            var overview=getData("/overview?refresh=true");
            assertEquals("UNAVAILABLE",overview.at("/content/mentorStatus").asText(),failure);
            assertTrue(overview.at("/content/mentor").isNull(),failure);
            assertEquals(1,overview.at("/content/todos/pendingCount").asInt());
            assertEquals("CONNECTED",getData("/connection").path("status").asText());
            assertNotNull(repository.find(1002L).orElseThrow().credentialCipher());
        }
        int before=calls.get();assertEquals("UNAVAILABLE",getData("/overview").at("/content/mentorStatus").asText());
        getData("/todos");getData("/notifications");assertEquals(before,calls.get());
        mentorMode="OK";
        var recovered=getData("/overview?refresh=true");
        assertEquals("BOUND",recovered.at("/content/mentorStatus").asText());
        assertEquals("tutor-A",recovered.at("/content/mentor/tutorNo").asText());
        mentorMode="FAIL";
        assertEquals(1,getData("/todos?refresh=true").at("/content/pendingCount").asInt());
        assertEquals(1,getData("/notifications?refresh=true").at("/content/unreadCount").asInt());
        mvc.perform(post("/api/app/pdm/sync").header("Authorization","Bearer "+appToken)).andExpect(status().isOk())
                .andExpect(jsonPath("$.data.content.mentorStatus").value("UNAVAILABLE"));
    }
    @Test void emptyFeedbackAndUnsupportedDayAreDistinctFromUnavailable() throws Exception {
        importA();
        for(String period:List.of("WEEK","MONTH")) {
            getData("/records?period="+period);
            for(String kind:List.of("PLAN","SUMMARY")) {
                for(String empty:List.of("NULL","EMPTY")) {
                    reviewMode=empty;
                    var record=getData("/records/record-A?period="+period+"&kind="+kind);
                    assertEquals("EMPTY",record.at("/content/mentorReviewsStatus").asText());
                    assertTrue(record.at("/content/mentorReviews").isEmpty());
                    assertEquals("record-A",record.at("/content/detail/id").asText());
                }
            }
        }
        getData("/records?period=DAY");reviewMode="HTTP401";
        int before=calls.get();
        var day=getData("/records/record-A?period=DAY&kind=SUMMARY");
        assertEquals("NOT_SUPPORTED",day.at("/content/mentorReviewsStatus").asText());
        assertEquals(before+1,calls.get()); // Only the detail request, no speculative DAY review request.
    }
    @Test void feedbackErrorsRetainPlanAndSummaryAndCanRecover() throws Exception {
        importA();getData("/records?period=WEEK");
        for(String failure:List.of("FAIL","BUSINESS_FAIL","MALFORMED","MISSING_CODE","NO_DATA","WRONG_SHAPE","TIMEOUT")) {
            reviewMode=failure;
            for(String kind:List.of("PLAN","SUMMARY")) {
                var record=getData("/records/record-A?period=WEEK&kind="+kind);
                assertEquals("UNAVAILABLE",record.at("/content/mentorReviewsStatus").asText(),failure);
                assertTrue(record.at("/content/mentorReviews").isArray());
                assertTrue(record.at("/content/mentorReviews").isEmpty());
                assertEquals("record-A",record.at("/content/detail/id").asText());
            }
            assertEquals("CONNECTED",getData("/connection").path("status").asText());
        }
        reviewMode="OK";
        assertEquals("AVAILABLE",getData("/records/record-A?period=WEEK&kind=SUMMARY").at("/content/mentorReviewsStatus").asText());
    }
    @Test void optionalEndpointExpiryStillPurgesCipherAndCache() throws Exception {
        for(String endpoint:List.of("MENTOR","REVIEWS")) for(String expiry:List.of("HTTP401","EXPIRED")) {
            mentorMode="OK";reviewMode="OK";importA();getData("/overview");getData("/records?period=WEEK");
            String path;
            if(endpoint.equals("MENTOR")) {mentorMode=expiry;path="/overview?refresh=true";}
            else {reviewMode=expiry;path="/records/record-A?period=WEEK&kind=SUMMARY";}
            mvc.perform(get("/api/app/pdm"+path).header("Authorization","Bearer "+appToken))
                    .andExpect(status().isUnauthorized()).andExpect(jsonPath("$.code").value("PDM_401_01"));
            assertEquals("REAUTH_REQUIRED",getData("/connection").path("status").asText());
            assertNull(repository.find(1002L).orElseThrow().credentialCipher());
            mvc.perform(get("/api/app/pdm/todos").header("Authorization","Bearer "+appToken)).andExpect(status().isUnauthorized());
        }
    }
    @Test void importToEveryDisplayEndpointAndReadDoesNotCompleteTodo() throws Exception {
        var imported=importA();assertEquals("school-A",imported.at("/data/account/pdmUserId").asText());assertFalse(imported.at("/data/identityVerified").asBoolean());assertTrue(imported.at("/data/expiresAt").isNull());
        String stored=repository.find(1002L).orElseThrow().credentialCipher();assertTrue(stored.startsWith("enc:v1:"));assertFalse(stored.contains(TOKEN_A));
        var overview=getData("/overview");assertEquals(1,overview.at("/content/todos/pendingCount").asInt());assertEquals(1,overview.at("/content/todos/completedCount").asInt());
        assertEquals("PDM_TERM_GOAL",overview.at("/content/todos/items/0/action/target").asText());assertTrue(overview.at("/content/todos/items/0/dueDate").isNull());
        int oldCalls=calls.get();getData("/todos");getData("/notifications");assertEquals(oldCalls,calls.get());
        String noticeId=overview.at("/content/notifications/items/0/id").asText();getData("/notifications/"+noticeId);
        mvc.perform(post("/api/app/pdm/notifications/"+noticeId+"/read").header("Authorization","Bearer "+appToken)).andExpect(status().isOk());
        mvc.perform(post("/api/app/pdm/notifications/"+noticeId+"/read").header("Authorization","Bearer "+appToken)).andExpect(status().isOk());
        assertEquals(0,getData("/notifications").at("/content/unreadCount").asInt());assertEquals(1,getData("/todos").at("/content/pendingCount").asInt());
        getData("/records?period=WEEK");var detail=getData("/records/record-A?period=WEEK&kind=SUMMARY");assertEquals(0.9,detail.at("/content/detail/finishRate").asDouble());assertEquals(1,detail.at("/content/mentorReviews").size());
        getData("/records/record-A?period=WEEK&kind=PLAN");assertTrue(queries.stream().anyMatch(q->q.contains("recordType=5")));assertTrue(queries.stream().anyMatch(q->q.contains("accountNo=school-A")));
        getData("/records?period=MONTH");getData("/records?period=DAY");getData("/term-options");assertTrue(getData("/term-goal").path("content").isNull());
        var achievements=getData("/achievements");assertEquals(3,achievements.at("/content/credits/pdmCredit/completed").asInt());assertTrue(achievements.at("/content/employment").isNull());
        mvc.perform(post("/api/app/pdm/sync").header("Authorization","Bearer "+appToken)).andExpect(status().isOk());assertTrue(calls.get()>oldCalls);
        System.out.println("PDM_FLOW import=CONNECTED pending=1 unread=1->0 pendingAfterRead=1 records=OK review=OK achievements=OK sync=OK");
    }
    @Test void replacementRequiresConfirmationAndClearsOldAccountState() throws Exception {
        importA();String id=getData("/notifications").at("/content/items/0/id").asText();
        mvc.perform(post("/api/app/pdm/notifications/"+id+"/read").header("Authorization","Bearer "+appToken)).andExpect(status().isOk());getData("/records");
        importToken(TOKEN_B,false,409);assertEquals("school-A",getData("/connection").at("/account/pdmUserId").asText());
        importToken(TOKEN_B,true,200);assertEquals(1,getData("/notifications").at("/content/unreadCount").asInt());
        mvc.perform(get("/api/app/pdm/records/record-A").header("Authorization","Bearer "+appToken)).andExpect(status().isNotFound());
        assertEquals(0,jdbc.queryForObject("SELECT COUNT(*) FROM pdm_notification_read WHERE user_id=1002",Integer.class));
    }
    @Test void localUsersAreIsolatedAndNoPdmIdentityClaimChangesPlatformIdentity() throws Exception {
        importA();
        mvc.perform(get("/api/app/pdm/overview").header("Authorization","Bearer "+otherToken)).andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("PDM_409_01"));
        assertEquals("requester",jdbc.queryForObject("SELECT username FROM sys_user WHERE id=1002",String.class));
        assertTrue(repository.find(1001L).isEmpty());
    }
    @Test void expiredCredentialMarksReauthAndPurgesCipherAndCachedData() throws Exception {
        importA();getData("/overview");mode="EXPIRED";
        mvc.perform(post("/api/app/pdm/sync").header("Authorization","Bearer "+appToken)).andExpect(status().isUnauthorized()).andExpect(jsonPath("$.code").value("PDM_401_01"));
        assertEquals("REAUTH_REQUIRED",getData("/connection").path("status").asText());assertNull(repository.find(1002L).orElseThrow().credentialCipher());
        mvc.perform(get("/api/app/pdm/todos").header("Authorization","Bearer "+appToken)).andExpect(status().isUnauthorized());mode="OK";importA();getData("/overview");
    }
    @Test void upstreamFailureRetainsCredentialsAndCanRecover() throws Exception {
        importA();getData("/overview");String cipher=repository.find(1002L).orElseThrow().credentialCipher();mode="FAIL";
        mvc.perform(post("/api/app/pdm/sync").header("Authorization","Bearer "+appToken)).andExpect(status().isBadGateway());
        assertEquals("UNAVAILABLE",getData("/connection").path("status").asText());assertEquals(cipher,repository.find(1002L).orElseThrow().credentialCipher());
        mode="OK";getData("/overview");assertEquals("CONNECTED",getData("/connection").path("status").asText());
    }
    @Test void invalidReplacementDoesNotDestroyExistingConnection() throws Exception {
        importA();String revision=repository.find(1002L).orElseThrow().revision();mode="EXPIRED";importToken(TOKEN_B,true,401);
        assertEquals(revision,repository.find(1002L).orElseThrow().revision());assertEquals("CONNECTED",getData("/connection").path("status").asText());
    }
    @Test void malformedRedirectAndOversizedResponsesAreErrorsNotEmptyData() throws Exception {
        for(String next:List.of("MALFORMED","MISSING_CODE","REDIRECT","OVERSIZED")) {
            mode=next;importToken(TOKEN_A,false,502);assertTrue(repository.find(1002L).isEmpty());
        }
        mode="HTTP401";importToken(TOKEN_A,false,401);
    }
    @Test void disconnectPurgesCredentialsReadsAndRecordReferences() throws Exception {
        importA();getData("/records");mvc.perform(delete("/api/app/pdm/connection").header("Authorization","Bearer "+appToken)).andExpect(status().isOk());
        assertEquals("DISCONNECTED",getData("/connection").path("status").asText());
        assertEquals(0,jdbc.queryForObject("SELECT COUNT(*) FROM pdm_record_ref WHERE user_id=1002",Integer.class));
        mvc.perform(get("/api/app/pdm/overview").header("Authorization","Bearer "+appToken)).andExpect(status().isConflict());
    }
    @Test void authValidationAndRecordAccessAreEnforced() throws Exception {
        mvc.perform(get("/api/app/pdm/connection")).andExpect(status().isUnauthorized());
        mvc.perform(post("/api/app/pdm/import").header("Authorization","Bearer "+appToken).contentType("application/json").content("{\"url\":\"\"}" )).andExpect(status().isBadRequest());
        importA();int old=calls.get();
        for(String path:List.of("/records?period=INVALID","/records?pageSize=101","/records?startDate=bad","/records?startDate=2026-11-02&endDate=2026-11-01"))
            mvc.perform(get("/api/app/pdm"+path).header("Authorization","Bearer "+appToken)).andExpect(status().isBadRequest());
        mvc.perform(get("/api/app/pdm/records/foreign-record").header("Authorization","Bearer "+appToken)).andExpect(status().isNotFound());
        assertEquals(old,calls.get());
    }
    @Test void openApiListsImportAndDisplayRoutes() throws Exception {
        var spec=json.readTree(mvc.perform(get("/v3/api-docs")).andExpect(status().isOk()).andReturn().getResponse().getContentAsString());
        for(String path:List.of("/import","/connection","/sync","/overview","/todos","/notifications","/records","/achievements","/term-goal")) assertTrue(spec.path("paths").has("/api/app/pdm"+path),path);
    }
}
