package com.studenthub.modules.p1;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.studenthub.exception.BusinessException;
import com.studenthub.modules.aichat.entity.AiMessageEntity;
import com.studenthub.modules.aichat.mapper.AiMessageMapper;
import com.studenthub.modules.aichat.service.AiConversationService;
import com.studenthub.modules.aichat.service.AiTodoService;
import com.studenthub.modules.screen.service.AppAnnouncementService;
import org.junit.jupiter.api.*;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.transaction.annotation.Transactional;
import static org.junit.jupiter.api.Assertions.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest(properties="spring.datasource.url=jdbc:h2:mem:p1messages;MODE=MySQL;DB_CLOSE_DELAY=-1") @AutoConfigureMockMvc @ActiveProfiles("test")
class P1MessageIntegrationTest {
    @Autowired AppAnnouncementService announcements;
    @Autowired AiTodoService todos;
    @Autowired AiConversationService chats;
    @Autowired AiMessageMapper messages;
    @Autowired JdbcTemplate jdbc;
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    String token;
    @BeforeEach void seed() throws Exception {
        jdbc.update("DELETE FROM app_announcement_read");
        jdbc.update("DELETE FROM screen_notice");
        jdbc.update("DELETE FROM ai_todo");
        notice(998001,"APP","PUBLISHED","真实公告正文\n第二段材料");
        notice(998002,"APP","DRAFT","未发布内容");
        notice(998003,"SCREEN","PUBLISHED","仅大屏可见");
        token=json.readTree(mvc.perform(post("/api/common/auth/login").contentType("application/json").content("{\"username\":\"requester\",\"password\":\"DevOnly123!\"}"))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString()).path("data").path("accessToken").asText();
    }
    void notice(long id,String channel,String status,String content) {
        jdbc.update("INSERT INTO screen_notice(id,notice_type,title,summary,content,publish_date,sort_order,enabled,channel,publish_status) VALUES(?,'NOTICE','P1公告','摘要',?,CURRENT_DATE,0,true,?,?)",id,content,channel,status);
    }
    long message(String role,String status) {
        var conversation=chats.createConversation(1002L,"P1待办");
        var m=new AiMessageEntity();m.setConversationId(conversation.conversationId());m.setRole(role);m.setStatus(status);m.setContent("请查看课表");
        m.setActions("[{\"type\":\"SCHEDULE\",\"label\":\"查看课表\",\"itemCode\":\"SCHEDULE-VIEW\",\"url\":\"/pages/schedule/index\"}]");
        messages.insert(m);return m.getId();
    }
    @Test void announcementDetailReadAndScopeAreAccurate() throws Exception {
        assertEquals(1,announcements.page(1002L,1,20).getTotal());
        assertEquals("真实公告正文\n第二段材料",announcements.detail(1002L,998001L).content());
        assertEquals(1,announcements.unread(1002L));
        assertThrows(BusinessException.class,()->announcements.detail(1002L,998002L));
        assertThrows(BusinessException.class,()->announcements.read(1002L,998003L));
        for(int i=0;i<2;i++)mvc.perform(post("/api/app/announcements/998001/read").header("Authorization","Bearer "+token)).andExpect(status().isOk());
        assertEquals(0,announcements.unread(1002L));assertEquals(1,announcements.unread(1003L));
        assertTrue(announcements.detail(1002L,998001L).read());
        assertEquals(1,jdbc.queryForObject("SELECT COUNT(*) FROM app_announcement_read",Integer.class));
    }
    @Test void readAllDoesNotMarkDraftOrFutureAnnouncementsAsRead() {
        announcements.readAll(1002L);announcements.readAll(1002L);
        assertEquals(0,announcements.unread(1002L));assertEquals(1,announcements.unread(1003L));
        jdbc.update("UPDATE screen_notice SET publish_status='PUBLISHED' WHERE id=998002");
        notice(998004,"APP","PUBLISHED","新公告");
        assertEquals(2,announcements.unread(1002L));
        assertEquals(1,announcements.page(1002L,2,2).getRecords().size());
    }
    @Test void todoOwnershipIdempotencyAndExplicitState() {
        long msg=message("ASSISTANT","OK");
        var a=todos.add(1002L,msg,0);var b=todos.add(1002L,msg,0);
        assertEquals(a.id(),b.id());assertEquals("查看课表",a.title());assertEquals(1,todos.pending(1002L));
        assertThrows(BusinessException.class,()->todos.add(1003L,msg,0));
        assertThrows(BusinessException.class,()->todos.state(1003L,a.id(),"DONE"));
        assertThrows(BusinessException.class,()->todos.add(1002L,msg,1));
        assertThrows(BusinessException.class,()->todos.add(1002L,message("USER","OK"),0));
        assertThrows(BusinessException.class,()->todos.add(1002L,message("ASSISTANT","FAILED"),0));
        assertEquals(0,todos.list(1003L).size());
        todos.state(1002L,a.id(),"DONE");assertEquals(0,todos.pending(1002L));
        assertNotNull(todos.list(1002L).get(0).completedAt());
        assertEquals("DONE",todos.add(1002L,msg,0).state());
        todos.state(1002L,a.id(),"OPEN");assertEquals(1,todos.pending(1002L));assertNull(todos.list(1002L).get(0).completedAt());
    }
    @Test void allReadPreservesTodoAndSummaryUsesRealCounts() throws Exception {
        todos.add(1002L,message("ASSISTANT","OK"),0);
        mvc.perform(get("/api/app/messages/category-summary").header("Authorization","Bearer "+token))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.announcementUnread").value(1)).andExpect(jsonPath("$.data.aiTodoCount").value(1));
        mvc.perform(post("/api/app/messages/read-all").header("Authorization","Bearer "+token))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.totalUnread").value(0)).andExpect(jsonPath("$.data.aiTodoCount").value(1));
        assertEquals(1,todos.pending(1002L));
    }
    @Test void concurrentDuplicateAddsKeepOneTodo() throws Exception {
        long msg=message("ASSISTANT","OK");
        var pool=java.util.concurrent.Executors.newFixedThreadPool(8);
        try {
            var start=new java.util.concurrent.CountDownLatch(1);
            var jobs=new java.util.ArrayList<java.util.concurrent.Future<Long>>();
            for(int i=0;i<8;i++)jobs.add(pool.submit(()->{start.await();return todos.add(1002L,msg,0).id();}));
            start.countDown();var ids=new java.util.HashSet<Long>();
            for(var job:jobs)ids.add(job.get(10,java.util.concurrent.TimeUnit.SECONDS));
            assertEquals(1,ids.size());assertEquals(1,todos.pending(1002L));
        } finally {pool.shutdownNow();}
    }
    @Test void oldTodoOutsideFirstPageCanBeAddedAgain() {
        long msg=message("ASSISTANT","OK");var old=todos.add(1002L,msg,0);
        for(int i=0;i<201;i++)jdbc.update("INSERT INTO ai_todo(id,user_id,message_id,action_index,title,action_json,created_at) VALUES(?,1002,?,0,'另一个待办','{}',DATEADD('DAY',1,CURRENT_TIMESTAMP))",999000L+i,999000L+i);
        assertEquals(200,todos.list(1002L).size());assertEquals(2,todos.list(1002L,2).size());
        assertEquals(old.id(),todos.add(1002L,msg,0).id());
    }
}
