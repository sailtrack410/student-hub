package com.studenthub.modules.message;
import com.studenthub.modules.notification.service.NotificationService;
import com.studenthub.modules.notification.controller.dto.MyNotificationQuery;
import com.studenthub.modules.notification.service.dto.NotificationSendCommand;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.jdbc.core.JdbcTemplate;
import static org.junit.jupiter.api.Assertions.*;
@SpringBootTest @ActiveProfiles("test") @Transactional
class UnreadStateIntegrationTest {
 @Autowired NotificationService n;
 @Autowired JdbcTemplate jdbc;
 @Test void unreadOnlyMatchesCountAndReadingPublishesRecipientInvalidation() {
  jdbc.update("DELETE FROM notification WHERE recipient_id=1002");
  n.send(new NotificationSendCommand(1002L,"REQUEST","一","一",null,null));
  n.send(new NotificationSendCommand(1002L,"REQUEST","二","二",null,null));
  var page=n.pageMy(1002L,new MyNotificationQuery(1,20,true,false));assertEquals(2,page.getTotal());
  n.markRead(1002L,page.getRecords().get(0).notificationId());
  assertEquals(1,n.pageMy(1002L,new MyNotificationQuery(1,20,true,false)).getTotal());
  assertTrue(jdbc.queryForObject("SELECT COUNT(*) FROM delivery_outbox WHERE recipient_id=1002 AND topic='REALTIME' AND payload_json LIKE '%UNREAD_CHANGED%'",Integer.class)>0);
 }
}
