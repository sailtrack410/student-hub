package com.studenthub.modules.home;

import com.studenthub.common.PageResult;
import com.studenthub.modules.home.mapper.CampusNameMapper;
import com.studenthub.modules.home.service.impl.HomeDashboardServiceImpl;
import com.studenthub.modules.identity.security.AuthenticatedUser;
import com.studenthub.modules.message.service.InboxService;
import com.studenthub.modules.schedule.controller.dto.ScheduleNextCourseResponse;
import com.studenthub.modules.schedule.service.ScheduleService;
import com.studenthub.modules.screen.service.ScreenAdminService;
import com.studenthub.modules.servicerequest.mapper.ServiceRequestMapper;
import org.junit.jupiter.api.Test;

import java.time.LocalDate;
import java.util.List;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;

class HomeDashboardServiceTest {
    @Test
    void oneScheduleSnapshotSurvivesRequestAndUnreadFailures() {
        var schedule = mock(ScheduleService.class);
        var requests = mock(ServiceRequestMapper.class);
        var inbox = mock(InboxService.class);
        var screen = mock(ScreenAdminService.class);
        var user = new AuthenticatedUser(1002L, 1L, 10L, "requester", "测试", "STUDENT",
                "APPROVED", List.of(), List.of(), null, null);
        var course = new ScheduleNextCourseResponse.CourseView("物理", "王老师", "教室", 1, 1, 2, "08:00");
        when(schedule.nextCourse(user)).thenReturn(new ScheduleNextCourseResponse(true, course, null, 6, LocalDate.now()));
        when(screen.pageAppAnnouncements(1, 1)).thenReturn(PageResult.of(1, 1, 0, List.of()));
        when(requests.homeRequest(user.userId())).thenThrow(new IllegalStateException());
        when(inbox.categorySummary(user)).thenThrow(new IllegalStateException());
        var service = new HomeDashboardServiceImpl(mock(CampusNameMapper.class), schedule, screen, requests, inbox);
        var dashboard = service.dashboard(user);
        verify(schedule, times(1)).nextCourse(user);
        assertEquals(6, dashboard.academicInfo().academicWeek());
        assertEquals("物理", dashboard.nextSchedule().courseName());
        assertEquals(List.of("requests", "unread"), dashboard.unavailableSections());
    }
}
