package com.studenthub.modules.p1;

import com.studenthub.common.ErrorCode;
import com.studenthub.exception.BusinessException;
import com.studenthub.modules.aichat.controller.dto.*;
import com.studenthub.modules.aichat.intent.*;
import com.studenthub.modules.aichat.service.AiConversationService;
import com.studenthub.modules.aichat.service.impl.AiConversationServiceImpl;
import com.studenthub.modules.grades.service.GradesService;
import com.studenthub.modules.grades.controller.dto.GradeReportResponse;
import com.studenthub.modules.identity.security.AuthenticatedUser;
import org.junit.jupiter.api.*;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.transaction.annotation.Transactional;
import java.time.LocalDate;
import java.util.*;
import java.util.concurrent.atomic.AtomicReference;
import java.math.BigDecimal;
import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;
import static org.mockito.ArgumentMatchers.*;

@SpringBootTest(properties="spring.datasource.url=jdbc:h2:mem:p1ai;MODE=MySQL;DB_CLOSE_DELAY=-1") @ActiveProfiles("test")
class P1AiIntegrationTest {
    @Autowired AiAssistantDataService data;
    @Autowired AiConversationService service;
    @Autowired AiConversationServiceImpl impl;
    @Autowired JdbcTemplate jdbc;
    @MockitoBean GradesService grades;
    AuthenticatedUser user(long id,long campus){return new AuthenticatedUser(id,campus,null,"test","test","STUDENT","APPROVED",List.of(),List.of(),null,null);}
    @BeforeEach void guide(){
        jdbc.update("UPDATE service_item SET status='ENABLED',guide_content='第一步填写故障，第二步提交申请',material_list='现场照片、房间号',faq='进度在我的申请查询',sla_hours=48 WHERE id=1001");
    }
    @Test void guideHasRealFieldsSourceAndCampusBoundaries(){
        var resolved=data.resolveServiceItem("REPAIR-DORM",1L);
        for(String expected:List.of("第一步填写故障","现场照片","房间号","48","进度在我的申请查询"))assertTrue(resolved.contextText().contains(expected),expected);
        assertEquals(1,resolved.sources().size());assertTrue(resolved.sources().get(0).fileName().contains("宿舍报修"));
        assertTrue(data.resolveServiceItem("REPAIR-DORM",999L).sources().isEmpty());
        jdbc.update("UPDATE service_item SET guide_content=NULL,material_list=NULL,faq=NULL WHERE id=1001");
        assertTrue(data.resolveServiceItem("REPAIR-DORM",1L).contextText().contains("未配置"));
        jdbc.update("UPDATE service_item SET status='DISABLED' WHERE id=1001");
        assertTrue(data.resolveServiceItem("REPAIR-DORM",1L).actions().isEmpty());
    }
    @Test void normalAndStreamingRepliesPreserveGuideSources(){
        for(boolean stream:List.of(false,true)) {
            var u=user(1002,1);var c=service.createConversation(1002L,"指南来源");
            var request=new SendMessageRequest("宿舍报修流程和材料是什么",null,null,UUID.randomUUID().toString());
            AiMessageResponse response;
            if(stream){
                AtomicReference<AiMessageResponse> done=new AtomicReference<>();
                service.sendMessageStream(u,c.conversationId(),request,d->{},done::set,e->fail(e.toString()));response=done.get();
            } else response=service.sendMessage(u,c.conversationId(),request);
            assertNotNull(response);assertNotNull(response.sources());assertFalse(response.sources().isEmpty());
            assertTrue(response.sources().get(0).snippet().contains("现场照片"));
            assertEquals("SERVICE_APPLY",response.actions().get(0).type());
            assertFalse(service.listMessages(1002L,c.conversationId()).get(1).sources().isEmpty());
        }
    }
    GradeReportResponse report(){
        int y=LocalDate.now().getMonthValue()>=8?LocalDate.now().getYear():LocalDate.now().getYear()-1;
        String term=LocalDate.now().getMonthValue()>=2&&LocalDate.now().getMonthValue()<8?"第二学期":"第一学期";
        return new GradeReportResponse("ALL","EFFECTIVE",List.of(
                new GradeReportResponse.Term(y+"-"+(y+1)+"学年"+term,1,new BigDecimal("3"),List.of()),
                new GradeReportResponse.Term("2020-2021学年第一学期",2,new BigDecimal("8"),List.of())),
                new GradeReportResponse.Summary(3,new BigDecimal("11"),null,null,null,new BigDecimal("3.77"),null,null));
    }
    AiAssistantResolved resolve(AuthenticatedUser u,String q){return ReflectionTestUtils.invokeMethod(impl,"resolveGrades",u,q);}
    @Test void gradesUseCurrentUserAndPreserveValues(){
        var u=user(1002,1);when(grades.report(eq(u),eq("ALL"),eq("EFFECTIVE"),isNull(),isNull())).thenReturn(report());
        var result=resolve(u,"我的成绩与绩点");
        assertTrue(result.contextText().contains("3.77"));assertTrue(result.contextText().contains("2020-2021"));
        assertEquals("GRADES",result.actions().get(0).type());verify(grades).report(u,"ALL","EFFECTIVE",null,null);
    }
    @Test void currentTermNeverUsesOverallGpaOrOtherTerms(){
        when(grades.report(any(),anyString(),anyString(),isNull(),isNull())).thenReturn(report());
        var result=resolve(user(1002,1),"本学期成绩");
        assertFalse(result.contextText().contains("2020-2021"));assertFalse(result.contextText().contains("3.77"));
        assertTrue(result.contextText().contains("\"summary\":null"));assertTrue(result.contextText().contains("未提供该学期合计"));
    }
    @Test void missingAuthenticationDoesNotFabricateGrades(){
        var u=user(1003,1);when(grades.report(eq(u),anyString(),anyString(),isNull(),isNull())).thenThrow(new BusinessException(ErrorCode.INVALID_PARAMETER,"请先完成教务认证"));
        var result=resolve(u,"成绩");assertTrue(result.contextText().contains("读取未成功"));assertTrue(result.contextText().contains("请先完成教务认证"));
        verify(grades).report(u,"ALL","EFFECTIVE",null,null);
    }
    @Test void classifierRoutesGradesAndPublicRepair(){
        var classifier=new AiIntentClassifier();
        assertEquals(AiIntent.GRADES,classifier.classify("本学期成绩").intent());
        assertEquals("REPAIR-PUBLIC",classifier.classify("教室投影坏了怎么报修").itemCode());
    }
}
