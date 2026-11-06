package com.studenthub.modules.jwquery;

import com.studenthub.exception.BusinessException;
import com.studenthub.integration.jw.query.*;
import com.studenthub.modules.jwauth.entity.JwBindingEntity;
import com.studenthub.modules.jwauth.mapper.JwBindingMapper;
import com.studenthub.modules.jwauth.security.JwSessionStore;
import com.studenthub.modules.jwquery.service.JwReadQueryService;
import org.junit.jupiter.api.*;
import java.time.*;
import java.util.*;
import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;

class JwReadQueryServiceTest {
    JwBindingMapper bindings; JwSessionStore sessions; KingosoftExamClient exams;
    KingosoftClassroomClient rooms; JwReadQueryService service; JwBindingEntity binding;
    @BeforeEach void setup() {
        bindings=mock(JwBindingMapper.class);sessions=mock(JwSessionStore.class);
        exams=mock(KingosoftExamClient.class);rooms=mock(KingosoftClassroomClient.class);
        service=new JwReadQueryService(bindings,sessions,exams,rooms);
        binding=new JwBindingEntity();binding.setId(1L);binding.setVersion(0);binding.setIdentityKind("STUDENT");
        binding.setAuthStatus("AUTHENTICATED");binding.setSessionExpiresAt(LocalDateTime.now().plusHours(1));
        when(bindings.findByUserId(anyLong())).thenReturn(binding);
        when(sessions.find(anyLong())).thenReturn(Optional.of(new JwSessionStore.JwSession("cookie-A","home")));
        when(exams.semesters(anyString())).thenReturn(List.of(new JwOption("20260","第一学期")));
        when(exams.rounds(anyString(),anyString())).thenReturn(List.of(new JwOption("1","补考")));
        when(exams.exams(anyString(),any(),any())).thenReturn(List.of());
        when(rooms.semesters(anyString())).thenReturn(List.of(new JwOption("20260","第一学期")));
        when(rooms.campuses(anyString())).thenReturn(List.of(new JwOption("01","安州")));
        when(rooms.buildings(anyString(),anyString())).thenReturn(List.of(new JwOption("B1","一教")));
        when(rooms.types(anyString())).thenReturn(List.of(new JwOption("T1","普通教室")));
        when(rooms.empty(anyString(),anyString(),anyString(),anyString(),anyString(),anyInt(),anyInt(),anyList())).thenReturn(List.of(
            new KingosoftClassroomClient.Room("101","安州","普通教室",60,true),
            new KingosoftClassroomClient.Room("102","安州","普通教室",120,true),
            new KingosoftClassroomClient.Room("平台","安州","场地",200,false)));
    }
    @Test void cacheIsBoundToUserAndSchoolSession() {
        service.examReport(1L,null,null);service.examReport(1L,null,null);
        verify(exams,times(1)).exams(anyString(),any(),any());
        service.examReport(2L,null,null);verify(exams,times(2)).exams(anyString(),any(),any());
        when(sessions.find(1L)).thenReturn(Optional.of(new JwSessionStore.JwSession("cookie-B","home")));
        service.examReport(1L,null,null);verify(exams,times(3)).exams(anyString(),any(),any());
    }
    @Test void checksExpiryBeforeReturningCachedData() {
        service.examReport(1L,null,null);binding.setSessionExpiresAt(LocalDateTime.now().minusSeconds(1));
        assertEquals("JW_401_02",assertThrows(BusinessException.class,()->service.examReport(1L,null,null)).getCode());
        verify(sessions).delete(1L);verify(bindings).updateById(argThat((JwBindingEntity b)->"EXPIRED".equals(b.getAuthStatus())));
        verify(exams,times(1)).exams(anyString(),any(),any());
    }
    @Test void upstreamFailureDoesNotExpireBindingButLoginExpiryDoes() {
        when(exams.semesters(anyString())).thenThrow(JwQueryTransport.upstream());
        assertEquals("JW_502_01",assertThrows(BusinessException.class,()->service.examFilters(1L,null)).getCode());
        verify(sessions,never()).delete(anyLong());
        doThrow(new BusinessException(com.studenthub.common.ErrorCode.JW_SESSION_EXPIRED)).when(exams).semesters(anyString());
        assertEquals("JW_401_02",assertThrows(BusinessException.class,()->service.examFilters(1L,null)).getCode());
        verify(sessions).delete(1L);
    }
    @Test void normalizesSectionsAndCachesOnlyMatchingUpstreamDimensions() {
        query(1L,5,"2,1-2",null,false,1,20);query(1L,5,"1-2",80,false,1,20);
        verify(rooms,times(1)).empty(anyString(),anyString(),anyString(),anyString(),anyString(),anyInt(),anyInt(),anyList());
        query(1L,6,"1-2",null,false,1,20);query(1L,5,"3-4",null,false,1,20);
        verify(rooms,times(3)).empty(anyString(),anyString(),anyString(),anyString(),anyString(),anyInt(),anyInt(),anyList());
    }
    @Test void capacityAndPaginationFollowPhysicalFiltering() {
        var r=query(1L,5,"1-2",null,false,2,1);
        assertEquals(3,r.upstreamTotal());assertEquals(1,r.excludedNonClassrooms());assertEquals(2,r.total());
        assertEquals("102",r.rooms().get(0).roomName());assertFalse(r.allDayFree());
        assertEquals(1,query(1L,5,"1-2",80,false,1,20).total());
        assertEquals(3,query(1L,5,null,null,true,1,20).total());
        assertTrue(query(1L,5,null,null,true,1,20).allDayFree());
        assertTrue(query(1L,5,"1-2",null,false,99,20).rooms().isEmpty());
    }
    @Test void rejectsUnknownPublishedOptionsAndInvalidSections() {
        assertThrows(BusinessException.class,()->service.examFilters(1L,"20261"));
        assertThrows(BusinessException.class,()->service.examReport(1L,null,"99"));
        assertThrows(BusinessException.class,()->service.classroomFilters(1L,null,"invalid"));
        for(String s:List.of("0","13","3-1","1,","a","1-13")) assertThrows(BusinessException.class,()->JwReadQueryService.parseSections(s));
        assertEquals(List.of(1,2,3,4),JwReadQueryService.parseSections("3-4,1,2,2"));
        assertThrows(BusinessException.class,()->query(1L,8,"1-2",null,false,1,20));
    }
    @Test void noPublishedTermsOrRoundsHasExplicitEmptyMeaning() {
        when(exams.semesters(anyString())).thenReturn(List.of());
        var empty=service.examReport(1L,null,null);assertTrue(empty.isEmpty());assertNull(empty.semesterCode());
        verify(exams,never()).rounds(anyString(),anyString());verify(exams,never()).exams(anyString(),any(),any());
        when(exams.rounds(anyString(),anyString())).thenReturn(List.of());
        when(exams.semesters(anyString())).thenReturn(List.of(new JwOption("20260","第一学期")));
        var noRound=service.examReport(2L,"20260",null);assertNull(noRound.round());assertTrue(noRound.isEmpty());
    }
    @Test void teacherIsExplicitlyUnsupported() {
        binding.setIdentityKind("TEACHER");
        assertEquals("AUTH_403",assertThrows(BusinessException.class,()->service.examFilters(1L,null)).getCode());
    }
    private com.studenthub.modules.jwquery.controller.dto.JwQueryResponses.ClassroomReport query(Long user,int day,String sections,Integer capacity,boolean non,int page,int size) {
        return service.emptyClassrooms(user,null,null,null,9,day,sections,null,capacity,non,page,size);
    }
}
