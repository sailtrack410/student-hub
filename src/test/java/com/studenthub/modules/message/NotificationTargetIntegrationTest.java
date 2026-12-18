package com.studenthub.modules.message;
import com.studenthub.modules.notification.service.*;
import com.studenthub.modules.notification.service.dto.NotificationSendCommand;
import com.studenthub.modules.notification.controller.dto.MyNotificationQuery;
import com.studenthub.modules.identity.security.AuthenticatedUser;
import com.studenthub.exception.BusinessException;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.jdbc.core.JdbcTemplate;
import java.util.List;
import static org.junit.jupiter.api.Assertions.*;
@SpringBootTest @ActiveProfiles("test") @Transactional
class NotificationTargetIntegrationTest {
 @Autowired NotificationService n;
 @Autowired NotificationTargetService targets;
 @Autowired JdbcTemplate jdbc;
 AuthenticatedUser user(long id) {return new AuthenticatedUser(id,1L,10L,"test","测试","STUDENT","APPROVED",List.of(),List.of(),null,null);}
 long notice(long uid,String type,long id) {
  n.send(new NotificationSendCommand(uid,"REQUEST","测试","测试",type,id));
  return n.pageMy(uid,new MyNotificationQuery(1,100,null,false)).getRecords().stream().filter(x->type.equals(x.relatedType())&&Long.valueOf(id).equals(x.relatedId())).findFirst().orElseThrow().notificationId();
 }
 @Test void requestsRemainUnreadUntilIndividualReadAndCompletedRequestsCanOpen() {
  jdbc.update("DELETE FROM notification WHERE recipient_id=1002");
  long first=notice(1002,"SERVICE_REQUEST",3001),second=notice(1002,"SERVICE_REQUEST",3003);
  assertEquals(3001L,targets.resolve(user(1002),first).id());
  assertEquals(3003L,targets.resolve(user(1002),second).id());
  assertEquals(2,n.unreadCount(1002L,false));
  n.markRead(1002L,first);assertEquals(1,n.unreadCount(1002L,false));
  assertEquals(3001L,targets.resolve(user(1002),first).id());
  assertThrows(BusinessException.class,()->targets.resolve(user(1003),first));
 }
 @Test void orderIdResolvesToOwnedRequestForRequesterAndOrderForAssignee() {
  long requester=notice(1002,"WORK_ORDER",4001),worker=notice(1003,"WORK_ORDER",4001);
  assertEquals("SERVICE_REQUEST",targets.resolve(user(1002),requester).type());
  assertEquals(3002L,targets.resolve(user(1002),requester).id());
  assertEquals("WORK_ORDER",targets.resolve(user(1003),worker).type());
  assertEquals(4001L,targets.resolve(user(1003),worker).id());
  long stranger=notice(1004,"WORK_ORDER",4001);
  assertThrows(BusinessException.class,()->targets.resolve(user(1004),stranger));
 }
 @Test void missingTargetsDoNotConsumeUnread() {
  long missing=notice(1002,"SERVICE_REQUEST",999999);
  long before=n.unreadCount(1002L,false);
  assertThrows(BusinessException.class,()->targets.resolve(user(1002),missing));
  assertEquals(before,n.unreadCount(1002L,false));
 }
}
