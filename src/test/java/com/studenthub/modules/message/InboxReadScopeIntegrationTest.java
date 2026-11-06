package com.studenthub.modules.message;

import com.studenthub.modules.notification.service.NotificationService;
import com.studenthub.modules.notification.service.dto.NotificationSendCommand;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.transaction.annotation.Transactional;
import com.fasterxml.jackson.databind.ObjectMapper;
import static org.junit.jupiter.api.Assertions.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@ActiveProfiles("test")
@Transactional
class InboxReadScopeIntegrationTest {
 @Autowired MockMvc mvc;
 @Autowired ObjectMapper json;
 @Autowired NotificationService notices;
 @Autowired JdbcTemplate jdbc;
 String token;
 @BeforeEach void seed() throws Exception {
  token=json.readTree(mvc.perform(post("/api/common/auth/login").contentType("application/json")
    .content("{\"username\":\"requester\",\"password\":\"DevOnly123!\"}"))
    .andExpect(status().isOk()).andReturn().getResponse().getContentAsString()).path("data").path("accessToken").asText();
  jdbc.update("DELETE FROM notification WHERE recipient_id IN (1002,1003)");
  jdbc.update("DELETE FROM community_direct_message WHERE receiver_id IN (1002,1003)");
  notices.send(new NotificationSendCommand(1002L,"REQUEST","流程","流程",null,null));
  notices.send(new NotificationSendCommand(1002L,"COMMUNITY_LIKE","互动","互动",null,null));
  notices.send(new NotificationSendCommand(1003L,"REQUEST","他人","他人",null,null));
  for(int i=0;i<205;i++)jdbc.update("INSERT INTO community_direct_message(id,campus_id,sender_id,receiver_id,content,created_at,updated_at,created_by,updated_by) VALUES(?,1,1003,1002,'私信',CURRENT_TIMESTAMP,CURRENT_TIMESTAMP,0,0)",908100L+i);
  jdbc.update("INSERT INTO community_direct_message(id,campus_id,sender_id,receiver_id,content,created_at,updated_at,created_by,updated_by) VALUES(908500,1,1002,1003,'他人私信',CURRENT_TIMESTAMP,CURRENT_TIMESTAMP,0,0)");
 }
 @Test void unifiedReadAllIncludesMessagesBeyondContactLimitAndIsIdempotent() throws Exception {
  for(int i=0;i<2;i++)mvc.perform(post("/api/app/messages/read-all").header("Authorization","Bearer "+token))
    .andExpect(status().isOk()).andExpect(jsonPath("$.data.totalUnread").value(0));
  assertEquals(0,notices.unreadCount(1002L,true));
  assertEquals(1,notices.unreadCount(1003L,false));
  assertEquals(1,jdbc.queryForObject("SELECT COUNT(*) FROM community_direct_message WHERE receiver_id=1003 AND read_at IS NULL",Integer.class));
 }
 @Test void communityReadAllDoesNotConsumeProcessOrDirectMessages() throws Exception {
  mvc.perform(post("/api/app/notifications/read-all?communityOnly=true").header("Authorization","Bearer "+token)).andExpect(status().isOk());
  assertEquals(0,notices.unreadCount(1002L,true));assertEquals(1,notices.unreadCount(1002L,false));
  assertEquals(205,jdbc.queryForObject("SELECT COUNT(*) FROM community_direct_message WHERE receiver_id=1002 AND read_at IS NULL",Integer.class));
 }
}
