package com.studenthub.modules.study;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.studenthub.common.ErrorCode;
import com.studenthub.exception.BusinessException;
import com.studenthub.integration.jw.query.JwOption;
import com.studenthub.integration.jw.query.KingosoftClassroomClient.Room;
import com.studenthub.integration.jw.query.KingosoftExamClient.Exam;
import com.studenthub.modules.jwauth.entity.JwBindingEntity;
import com.studenthub.modules.jwauth.mapper.JwBindingMapper;
import com.studenthub.modules.jwquery.controller.dto.JwQueryResponses.*;
import com.studenthub.modules.jwquery.service.JwReadQueryService;
import org.junit.jupiter.api.*;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import java.time.*;
import java.util.*;
import java.util.concurrent.atomic.AtomicReference;
import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;

@SpringBootTest(properties={"spring.datasource.url=jdbc:h2:mem:studychain;MODE=MySQL;DB_CLOSE_DELAY=-1","studenthub.jw.schedule-sync-enabled=false"})
@AutoConfigureMockMvc @ActiveProfiles("test")
class StudyChainIntegrationTest {
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @Autowired JdbcTemplate jdbc;
    @Autowired JwBindingMapper bindings;
    @Autowired StudyService service;
    @MockitoBean JwReadQueryService school;
    @MockitoBean(name="studyClock") Clock clock;
    AtomicReference<Instant> now=new AtomicReference<>();
    String token;
    final String base="/api/app/study";
    final Exam fixture=new Exam("C01","高等数学","2026-11-12","14:00-16:00","一教101","027","考试");

    @BeforeEach void setup() throws Exception {
        jdbc.update("DELETE FROM study_review");jdbc.update("DELETE FROM study_session");jdbc.update("DELETE FROM study_plan");jdbc.update("DELETE FROM study_exam_snapshot");
        now.set(Instant.parse("2026-11-07T02:00:00Z"));
        when(clock.instant()).thenAnswer(i->now.get());
        when(clock.withZone(any())).thenAnswer(i->Clock.fixed(now.get(),i.getArgument(0)));
        when(clock.getZone()).thenReturn(ZoneOffset.UTC);
        token=login("requester");
        var b=bindings.findByUserId(1002L);
        if(b==null){b=new JwBindingEntity();b.setUserId(1002L);b.setSsoAccount("study-student");b.setIdentityKind("STUDENT");b.setAuthStatus("AUTHENTICATED");b.setLastAuthAt(LocalDateTime.now());bindings.insert(b);}
        else {b.setSsoAccount("study-student");b.setIdentityKind("STUDENT");b.setAuthStatus("AUTHENTICATED");bindings.updateById(b);}
        when(school.examReport(eq(1002L),any(),any())).thenReturn(report(List.of(fixture)));
        when(school.classroomFilters(eq(1002L),any(),any())).thenReturn(new ClassroomFilters("20260","第一学期",List.of(new JwOption("20260","第一学期")),new JwOption("01","安州"),List.of(new JwOption("01","安州")),List.of(new JwOption("B1","一教")),List.of(new JwOption("T1","普通教室")),List.of(1,2,3,4,5,6,7,8,9,10,11,12),"KINGOSOFT",now.get()));
        when(school.emptyClassrooms(eq(1002L),any(),any(),any(),any(),any(),any(),any(),any(),anyBoolean(),any(),any()))
            .thenAnswer(i->new ClassroomReport("20260","第一学期",new JwOption("01","安州"),null,10,6,List.of(5,6),false,1,0,1,i.getArgument(10),i.getArgument(11),List.of(new Room("一教101","安州","普通教室",60,true)),"KINGOSOFT",now.get()));
    }
    private String login(String username) throws Exception {
        var r=mvc.perform(post("/api/common/auth/login").contentType("application/json").content(json.writeValueAsString(Map.of("username",username,"password","DevOnly123!")))).andReturn().getResponse();
        assertEquals(200,r.getStatus());return json.readTree(r.getContentAsString()).path("data").path("accessToken").asText();
    }
    private ExamReport report(List<Exam> exams) {return new ExamReport("20260","2026-2027第一学期","1","期末考试",exams.isEmpty(),exams.size(),exams,"STUDENT","查询成功","KINGOSOFT",now.get());}
    private JsonNode req(MockHttpServletRequestBuilder b, int status) throws Exception {
        var r=mvc.perform(b.header("Authorization","Bearer "+token)).andReturn().getResponse();
        assertEquals(status,r.getStatus(),r.getContentAsString());return json.readTree(r.getContentAsString());
    }
    private MockHttpServletRequestBuilder body(MockHttpServletRequestBuilder b,Object value) throws Exception {return b.contentType("application/json").content(json.writeValueAsString(value));}
    private long exam() throws Exception {return req(get(base+"/exams?semesterCode=20260&round=1"),200).path("data").path("exams").get(0).path("id").asLong();}
    private Map<String,Object> createBody(long exam,String key) {return Map.of("examId",String.valueOf(exam),"clientRequestId",key,"title","高数复习","targetScore",85,"note","复习积分与微分");}
    private long plan() throws Exception {return req(body(post(base+"/plans"),createBody(exam(),"plan-1")),200).path("data").path("plan").path("id").asLong();}
    private Map<String,Object> schedule(boolean mapping) {
        Map<String,Object> s=new LinkedHashMap<>(Map.of("title","复习积分","date","2026-11-07","startTime","14:10","endTime","15:45"));
        if(mapping)s.putAll(Map.of("campusId","01","classroomSemesterCode","20260","teachingWeek",10,"sections","5-6"));return s;
    }
    private long session(long p,boolean mapping) throws Exception {return req(body(post(base+"/plans/"+p+"/sessions"),Map.of("clientRequestId","session-1","schedule",schedule(mapping))),200).path("data").path("id").asLong();}
    private String sp(long p,long s){return base+"/plans/"+p+"/sessions/"+s;}
    private Map<String,Object> review(int version,boolean confirm) {return Map.of("expectedVersion",version,"summary","总体完成","strengths","基础题较好","weaknesses","综合题速度慢","nextActions","每周练习综合题","selfRating",80,"examEndedConfirmed",confirm);}

    @Test void completeExamPlanRoomExecutionAndReviewChain() throws Exception {
        long p=plan(),s=session(p,true);String path=sp(p,s);
        var context=req(get(path+"/classroom-context"),200).path("data");assertTrue(context.path("queryReady").asBoolean());assertEquals(6,context.path("weekday").asInt());
        var rooms=req(get(path+"/classrooms?minCapacity=50"),200).path("data");assertEquals("一教101",rooms.path("result").path("rooms").get(0).path("roomName").asText());
        verify(school).emptyClassrooms(1002L,"20260","01",null,10,6,"5,6",null,50,false,1,20);
        assertEquals(1,req(get(base+"/todos"),200).path("data").path("total").asInt());
        now.set(Instant.parse("2026-11-07T08:00:00Z"));
        req(body(put(path+"/state"),Map.of("expectedVersion",0,"state","COMPLETED","actualMinutes",90)),200);
        var detail=req(get(base+"/plans/"+p),200).path("data");assertEquals(100,detail.path("plan").path("completionPercent").asInt());assertEquals(90,detail.path("plan").path("actualMinutes").asInt());
        assertEquals(0,req(get(base+"/todos"),200).path("data").path("total").asInt());
        now.set(Instant.parse("2026-11-12T08:00:00Z"));
        var todos=req(get(base+"/todos"),200).path("data");assertEquals(1,todos.path("total").asInt());assertEquals("EXAM_REVIEW",todos.path("items").get(0).path("type").asText());
        var r=req(body(put(base+"/plans/"+p+"/review"),review(0,false)),200).path("data");assertEquals("SCHOOL_TIME",r.path("endEvidence").asText());assertEquals(1,r.path("version").asInt());
        assertEquals(0,req(get(base+"/todos"),200).path("data").path("total").asInt());
        req(body(put(base+"/plans/"+p+"/review"),review(1,false)),200);assertEquals(1,jdbc.queryForObject("SELECT COUNT(*) FROM study_review",Integer.class));
        System.out.println("STUDY_CHAIN PASS exam→plan→session→room→completion→review; todo 1→0→1→0");
    }
    @Test void stableExamIdsAndRescheduledExamUpdatesExistingPlan() throws Exception {
        long p=plan();long id=req(get(base+"/plans/"+p),200).path("data").path("plan").path("exam").path("id").asLong();
        when(school.examReport(eq(1002L),any(),any())).thenReturn(report(List.of(new Exam("C01","高等数学","2026-11-13","09:00-11:00","一教102","028","考试"))));
        var e=req(post(base+"/plans/"+p+"/sync-exam"),200).path("data").path("plan").path("exam");assertEquals(id,e.path("id").asLong());assertEquals("2026-11-13",e.path("examDate").asText());assertEquals("028",e.path("seatNo").asText());
    }
    @Test void planCreationIsIdempotentAndRejectsKeyReuseOrDuplicateExam() throws Exception {
        long e=exam();var b=createBody(e,"same");long id=req(body(post(base+"/plans"),b),200).path("data").path("plan").path("id").asLong();
        assertEquals(id,req(body(post(base+"/plans"),b),200).path("data").path("plan").path("id").asLong());
        var changed=new HashMap<>(b);changed.put("title","其他内容");assertEquals("STUDY_409_02",req(body(post(base+"/plans"),changed),409).path("code").asText());
        req(body(post(base+"/plans"),createBody(e,"different")),409);assertEquals(1,jdbc.queryForObject("SELECT COUNT(*) FROM study_plan",Integer.class));
    }
    @Test void sessionCreationIsIdempotentAndRejectsDifferentPayload() throws Exception {
        long p=plan();var b=Map.of("clientRequestId","same-session","schedule",schedule(false));long id=req(body(post(base+"/plans/"+p+"/sessions"),b),200).path("data").path("id").asLong();
        assertEquals(id,req(body(post(base+"/plans/"+p+"/sessions"),b),200).path("data").path("id").asLong());
        var changed=schedule(false);changed.put("title","不同学习内容");req(body(post(base+"/plans/"+p+"/sessions"),Map.of("clientRequestId","same-session","schedule",changed)),409);
    }
    @Test void classroomContextRequiresExplicitMappingAndNeverUsesDefaultAllDay() throws Exception {
        long p=plan(),s=session(p,false);String path=sp(p,s);
        var c=req(get(path+"/classroom-context"),200).path("data");assertFalse(c.path("queryReady").asBoolean());assertEquals(4,c.path("requiredFields").size());
        assertEquals("STUDY_409_03",req(get(path+"/classrooms"),409).path("code").asText());verify(school,never()).emptyClassrooms(any(),any(),any(),any(),any(),any(),any(),any(),any(),anyBoolean(),any(),any());
        var result=req(body(put(path),Map.of("expectedVersion",0,"schedule",schedule(true))),200).path("data");assertEquals(1,result.path("version").asInt());
        assertTrue(req(get(path+"/classroom-context"),200).path("data").path("queryReady").asBoolean());
    }
    @Test void validatesTimeSectionsScoresAndMalformedJsonWithoutWriting() throws Exception {
        long e=exam();var b=new HashMap<>(createBody(e,"bad-score"));b.put("targetScore",101);req(body(post(base+"/plans"),b),400);
        b.put("targetScore",new java.math.BigDecimal("85.125"));req(body(post(base+"/plans"),b),400);
        req(post(base+"/plans").contentType("application/json").content("{broken"),400);
        long p=plan();
        req(body(put(base+"/plans/"+p),Map.of("expectedVersion",0,"title","目标","targetScore",new java.math.BigDecimal("85.125"),"state","ACTIVE")),400);
        for(var change:List.of(Map.of("endTime","13:00"),Map.of("date","2026-11-06"),Map.of("sections","13"),Map.of("teachingWeek",0),Map.of("startTime","14:10:01"),Map.of("date","2026-11-13"),Map.of("campusId","wrong"))) {
            var s=schedule(true);s.putAll(change);req(body(post(base+"/plans/"+p+"/sessions"),Map.of("clientRequestId",UUID.randomUUID().toString(),"schedule",s)),400);
        }
        var bad=schedule(false);bad.put("date","not-a-date");req(body(post(base+"/plans/"+p+"/sessions"),Map.of("clientRequestId","bad-date","schedule",bad)),400);
        assertEquals(0,jdbc.queryForObject("SELECT COUNT(*) FROM study_session",Integer.class));
    }
    @Test void optimisticVersionsPreventPlanSessionAndReviewLostUpdates() throws Exception {
        long p=plan(),s=session(p,false);String path=sp(p,s);
        req(body(put(base+"/plans/"+p),Map.of("expectedVersion",0,"title","覆盖旧版本","state","ACTIVE")),409);
        req(body(put(path),Map.of("expectedVersion",0,"schedule",schedule(true))),200);
        req(body(put(path),Map.of("expectedVersion",0,"schedule",schedule(false))),409);
        req(body(put(path+"/state"),Map.of("expectedVersion",0,"state","CANCELLED")),409);
        now.set(Instant.parse("2026-11-13T00:00:00Z"));
        req(body(put(base+"/plans/"+p+"/review"),review(0,false)),200);req(body(put(base+"/plans/"+p+"/review"),review(0,false)),409);
    }
    @Test void blocksCompletionBeforeStudyStartsAndRequiresActualMinutes() throws Exception {
        long p=plan(),s=session(p,false);String path=sp(p,s);
        req(body(put(path+"/state"),Map.of("expectedVersion",0,"state","COMPLETED","actualMinutes",60)),409);
        now.set(Instant.parse("2026-11-07T08:00:00Z"));
        req(body(put(path+"/state"),Map.of("expectedVersion",0,"state","COMPLETED")),400);
        req(body(put(path+"/state"),Map.of("expectedVersion",0,"state","COMPLETED","actualMinutes",0)),400);
        req(body(put(path+"/state"),Map.of("expectedVersion",0,"state","CANCELLED","actualMinutes",10)),400);
    }
    @Test void cancelledPlanCancelsPendingSessionsAndStopsAllTodos() throws Exception {
        long p=plan();session(p,false);
        req(body(put(base+"/plans/"+p),Map.of("expectedVersion",1,"title","高数复习","state","COMPLETED")),409);
        var d=req(body(put(base+"/plans/"+p),Map.of("expectedVersion",1,"title","高数复习","state","CANCELLED")),200).path("data");
        assertEquals("CANCELLED",d.path("sessions").get(0).path("state").asText());assertEquals(1,d.path("plan").path("cancelledSessionCount").asInt());
        now.set(Instant.parse("2026-11-13T00:00:00Z"));assertEquals(0,req(get(base+"/todos"),200).path("data").path("total").asInt());
        req(body(put(base+"/plans/"+p+"/review"),review(0,false)),409);
        req(body(post(base+"/plans/"+p+"/sessions"),Map.of("clientRequestId","new","schedule",schedule(false))),409);
    }
    @Test void completedPlanMayStillHavePendingPostExamReview() throws Exception {
        long p=plan();req(body(put(base+"/plans/"+p),Map.of("expectedVersion",0,"title","高数复习","state","COMPLETED")),200);
        now.set(Instant.parse("2026-11-12T08:00:00Z"));assertEquals(1,req(get(base+"/todos"),200).path("data").path("total").asInt());
        req(body(put(base+"/plans/"+p+"/review"),review(0,false)),200);
    }
    @Test void preventsReviewBeforeKnownEndEvenWhenUserClaimsEnded() throws Exception {
        long p=plan();req(body(put(base+"/plans/"+p+"/review"),review(0,true)),409);
        now.set(Instant.parse("2026-11-12T07:59:59Z"));req(body(put(base+"/plans/"+p+"/review"),review(0,true)),409);
        now.set(Instant.parse("2026-11-12T08:00:00Z"));req(body(put(base+"/plans/"+p+"/review"),review(0,false)),200);
    }
    @Test void unknownTimeAllowsOnlyExplicitUserConfirmedReviewAndNoAutoTodo() throws Exception {
        when(school.examReport(eq(1002L),any(),any())).thenReturn(report(List.of(new Exam(null,"未知时间课程","待定","待定",null,null,null))));
        long p=plan();var d=req(get(base+"/plans/"+p),200).path("data").path("plan");assertEquals("UNKNOWN",d.path("exam").path("timeStatus").asText());assertEquals("UNKNOWN",d.path("reviewStatus").asText());
        req(body(put(base+"/plans/"+p+"/review"),review(0,false)),409);
        assertEquals("USER_CONFIRMED",req(body(put(base+"/plans/"+p+"/review"),review(0,true)),200).path("data").path("endEvidence").asText());
    }
    @Test void upstreamFailureDoesNotEraseSnapshotOrLocalPlan() throws Exception {
        long p=plan();when(school.examReport(eq(1002L),any(),any())).thenThrow(new BusinessException(ErrorCode.JW_QUERY_UNAVAILABLE));
        assertEquals("JW_502_01",req(post(base+"/plans/"+p+"/sync-exam"),502).path("code").asText());
        assertEquals("AVAILABLE",req(get(base+"/plans/"+p),200).path("data").path("plan").path("exam").path("sourceState").asText());
    }
    @Test void disappearedExamIsRetainedButDoesNotGenerateFalseReviewTodo() throws Exception {
        long p=plan();when(school.examReport(eq(1002L),any(),any())).thenReturn(report(List.of()));
        var d=req(post(base+"/plans/"+p+"/sync-exam"),200).path("data").path("plan");assertEquals("SOURCE_MISSING",d.path("exam").path("sourceState").asText());
        now.set(Instant.parse("2026-11-13T00:00:00Z"));assertEquals(0,req(get(base+"/todos"),200).path("data").path("total").asInt());
        req(body(put(base+"/plans/"+p+"/review"),review(0,false)),409);req(body(put(base+"/plans/"+p+"/review"),review(0,true)),200);
    }
    @Test void sameCourseMultipleExamsAreNotCollapsedAndExactDuplicatesAreDeduped() throws Exception {
        var other=new Exam("C01","高等数学","2026-11-13","14:00-16:00","一教102","028","考试");
        when(school.examReport(eq(1002L),any(),any())).thenReturn(report(List.of(fixture,other,fixture)));
        var e=req(get(base+"/exams"),200).path("data").path("exams");assertEquals(2,e.size());assertNotEquals(e.get(0).path("id").asText(),e.get(1).path("id").asText());
        assertEquals(e.get(0).path("id"),req(get(base+"/exams"),200).path("data").path("exams").get(0).path("id"));
    }
    @Test void cannotReadOrMutateOtherUsersDataAcrossAllNestedRoutes() throws Exception {
        long p=plan(),s=session(p,true);long exam=req(get(base+"/plans/"+p),200).path("data").path("plan").path("exam").path("id").asLong();token=login("worker");
        assertEquals(0,req(get(base+"/plans"),200).path("data").path("total").asInt());
        for(String path:List.of(base+"/plans/"+p,base+"/exams/"+exam,base+"/plans/"+p+"/review",sp(p,s)+"/classroom-context",sp(p,s)+"/classrooms"))req(get(path),404);
        req(body(put(base+"/plans/"+p),Map.of("expectedVersion",1,"title","unauthorized","state","CANCELLED")),404);
        req(body(post(base+"/plans/"+p+"/sessions"),Map.of("clientRequestId","hack","schedule",schedule(false))),404);
        req(body(put(sp(p,s)+"/state"),Map.of("expectedVersion",0,"state","CANCELLED")),404);
        req(body(put(sp(p,s)),Map.of("expectedVersion",0,"schedule",schedule(false))),404);
        req(body(put(base+"/plans/"+p+"/review"),review(0,true)),404);req(post(base+"/plans/"+p+"/sync-exam"),404);
        req(body(post(base+"/plans"),createBody(exam,"other-user")),404);
    }
    @Test void switchingSchoolAccountHidesOldPlansAndExamIds() throws Exception {
        long p=plan();var b=bindings.findByUserId(1002L);b.setSsoAccount("different-student");bindings.updateById(b);
        assertEquals(0,req(get(base+"/plans"),200).path("data").path("total").asInt());req(get(base+"/plans/"+p),404);
        b.setSsoAccount("study-student");bindings.updateById(b);req(get(base+"/plans/"+p),200);
    }
    @Test void localPlansRemainReadableAfterSchoolSessionExpires() throws Exception {
        long p=plan();var b=bindings.findByUserId(1002L);b.setAuthStatus("EXPIRED");bindings.updateById(b);
        when(school.examReport(eq(1002L),any(),any())).thenThrow(new BusinessException(ErrorCode.JW_SESSION_EXPIRED));
        req(get(base+"/plans/"+p),200);req(get(base+"/todos"),200);req(post(base+"/plans/"+p+"/sync-exam"),401);
    }
    @Test void paginationFiltersValidationAndNoSecrets() throws Exception {
        plan();var r=req(get(base+"/plans?page=2&pageSize=1"),200).path("data");assertEquals(1,r.path("total").asInt());assertTrue(r.path("items").isEmpty());
        assertEquals(0,req(get(base+"/plans?state=CANCELLED"),200).path("data").path("total").asInt());
        for(String path:List.of("/plans?page=0","/plans?pageSize=101","/plans?state=BAD","/todos?pageSize=0"))req(get(base+path),400);
        String output=req(get(base+"/plans"),200).toString();assertFalse(output.contains("study-student"));assertFalse(output.contains("JSESSIONID"));assertFalse(output.contains("accountKey"));
    }
    @Test void platformAuthenticationIsMandatory() throws Exception {
        assertEquals(401,mvc.perform(get(base+"/plans")).andReturn().getResponse().getStatus());
        assertEquals(401,mvc.perform(post(base+"/plans").contentType("application/json").content("{}")).andReturn().getResponse().getStatus());
    }
    @Test void savedReviewNullAndOverdueTodosHaveStableIds() throws Exception {
        long p=plan(),s=session(p,false);assertTrue(req(get(base+"/plans/"+p+"/review"),200).path("data").isNull());
        now.set(Instant.parse("2026-11-08T00:00:00Z"));var t=req(get(base+"/todos"),200).path("data").path("items").get(0);assertEquals("OVERDUE",t.path("state").asText());assertEquals("session:"+s,t.path("id").asText());
        assertEquals(t.path("id"),req(get(base+"/todos"),200).path("data").path("items").get(0).path("id"));
    }
    @Test void concurrentPlanRetriesCreateOnePersistentPlan() throws Exception {
        long e=exam();
        var request=new StudyDtos.CreatePlan("concurrent",e,"高数复习",new java.math.BigDecimal("85"),"复习积分");
        var pool=java.util.concurrent.Executors.newFixedThreadPool(4);
        try {
            var futures=new ArrayList<java.util.concurrent.Future<Long>>();
            for(int i=0;i<8;i++) futures.add(pool.submit(()->service.createPlan(1002L,request).plan().id()));
            Set<Long> ids=new HashSet<>();for(var f:futures)ids.add(f.get(20,java.util.concurrent.TimeUnit.SECONDS));
            assertEquals(1,ids.size());assertEquals(1,jdbc.queryForObject("SELECT COUNT(*) FROM study_plan",Integer.class));
        } finally {pool.shutdownNow();}
    }
    @Test void nestedSessionIdCannotBeUsedUnderAnotherOwnedPlan() throws Exception {
        long p=plan(),s=session(p,false);
        when(school.examReport(eq(1002L),any(),any())).thenReturn(report(List.of(new Exam("C02","大学英语","2026-11-14","14:00-16:00",null,null,"考试"))));
        long otherExam=exam();long other=req(body(post(base+"/plans"),createBody(otherExam,"plan-2")),200).path("data").path("plan").path("id").asLong();
        req(get(sp(other,s)+"/classroom-context"),404);
        req(body(put(sp(other,s)+"/state"),Map.of("expectedVersion",0,"state","CANCELLED")),404);
    }
    @Test void healthAndOpenApiExposeCompleteStudyContract() throws Exception {
        req(get("/api/common/system/health"),200);
        var doc=req(get("/v3/api-docs"),200).path("paths");
        assertTrue(doc.has(base+"/exams"));assertTrue(doc.has(base+"/plans/{id}/review"));
        assertTrue(doc.has(base+"/plans/{id}/sessions/{sessionId}/classrooms"));assertTrue(doc.has(base+"/todos"));
        long count=0;var names=doc.fieldNames();while(names.hasNext())if(names.next().startsWith(base+"/"))count++;
        System.out.println("STUDY_OPENAPI path_count="+count);assertEquals(12,count);
    }
    @Test void rejectsNewPlanForEndedExamButReturnsExistingIdempotentPlan() throws Exception {
        long e=exam();now.set(Instant.parse("2026-11-13T00:00:00Z"));req(body(post(base+"/plans"),createBody(e,"too-late")),409);
        now.set(Instant.parse("2026-11-07T02:00:00Z"));var b=createBody(e,"before");req(body(post(base+"/plans"),b),200);
        now.set(Instant.parse("2026-11-13T00:00:00Z"));req(body(post(base+"/plans"),b),200);
    }
}
