package com.studenthub.modules.home.service.impl;

import com.studenthub.modules.home.controller.dto.HomeDashboardResponse;
import com.studenthub.modules.home.mapper.CampusNameMapper;
import com.studenthub.modules.home.service.HomeDashboardService;
import com.studenthub.modules.identity.security.AuthenticatedUser;
import com.studenthub.modules.message.service.InboxService;
import com.studenthub.modules.schedule.controller.dto.ScheduleNextCourseResponse;
import com.studenthub.modules.schedule.service.ScheduleService;
import com.studenthub.modules.screen.controller.dto.AppAnnouncementResponse;
import com.studenthub.modules.screen.service.ScreenAdminService;
import com.studenthub.modules.servicerequest.service.RequestBusinessView;
import com.studenthub.modules.servicerequest.mapper.ServiceRequestMapper;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Service;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.format.TextStyle;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/**
 * 首页 BFF 实现（API需求清单 4.1）：所有子块独立兜底，单项异常不影响整体返回。
 * 聚合源：课表 nextCourse（已含周次）、APP 渠道最新 1 条公告、优先待验收和临近截止的申请、
 * 消息中心未读汇总。
 */
@Slf4j
@Service
@RequiredArgsConstructor
public class HomeDashboardServiceImpl implements HomeDashboardService {

    private final CampusNameMapper campusNameMapper;
    private final ScheduleService scheduleService;
    private final ScreenAdminService screenAdminService;
    private final ServiceRequestMapper serviceRequestMapper;
    private final InboxService inboxService;

    @Override
    public HomeDashboardResponse dashboard(AuthenticatedUser user) {
        LocalDate today = LocalDate.now();
        List<String> unavailable = new ArrayList<>();
        ScheduleNextCourseResponse schedule = null;
        try {
            schedule = scheduleService.nextCourse(user);
        } catch (RuntimeException exception) {
            unavailable.add("schedule");
            log.warn("首页 BFF 课程查询失败: {}", exception.getMessage());
        }
        HomeDashboardResponse.InProgressRequest request = null;
        try {
            request = inProgressRequest(user);
        } catch (RuntimeException exception) {
            unavailable.add("requests");
            log.warn("首页 BFF 申请查询失败: {}", exception.getMessage());
        }
        long unread = 0;
        try {
            unread = inboxService.categorySummary(user).totalUnread();
        } catch (RuntimeException exception) {
            unavailable.add("unread");
            log.warn("首页 BFF 未读数查询失败: {}", exception.getMessage());
        }
        return new HomeDashboardResponse(greeting(user),
                academicInfo(user, today, schedule == null ? 0 : schedule.week()),
                nextSchedule(schedule), latestAnnouncement(), request, unread, List.copyOf(unavailable));
    }

    private String greeting(AuthenticatedUser user) {
        int hour = LocalDateTime.now().getHour();
        String period = hour < 6 ? "夜深了" : hour < 12 ? "早安" : hour < 14 ? "午安" : hour < 18 ? "下午好" : "晚上好";
        return period + "，" + user.displayName();
    }

    private HomeDashboardResponse.AcademicInfo academicInfo(AuthenticatedUser user, LocalDate today, int week) {
        String campusName = null;
        try {
            campusName = campusNameMapper.nameOf(user.campusId());
        } catch (RuntimeException exception) {
            log.warn("首页 BFF 校区名查询失败: {}", exception.getMessage());
        }
        String weekDay = today.getDayOfWeek().getDisplayName(TextStyle.FULL, Locale.CHINA)
                .replace("星期", "周");
        String formatted = (campusName == null ? "" : campusName + " · ") + weekDay
                + (week > 0 ? " 第" + week + "周" : "");
        return new HomeDashboardResponse.AcademicInfo(campusName, weekDay, week, formatted);
    }

    private HomeDashboardResponse.NextSchedule nextSchedule(ScheduleNextCourseResponse next) {
        if (next == null || !next.hasCourse()) return null;
        ScheduleNextCourseResponse.CourseView view = next.current() != null ? next.current() : next.next();
        if (view == null) return null;
        return new HomeDashboardResponse.NextSchedule(view.courseName(), view.teacher(), view.location(),
                view.startSection(), view.endSection(), view.timeRange(), next.current() != null ? "ONGOING" : "UPCOMING");
    }

    private HomeDashboardResponse.AnnouncementCard latestAnnouncement() {
        try {
            return screenAdminService.pageAppAnnouncements(1, 1).getRecords().stream().findFirst()
                    .map(this::toAnnouncementCard).orElse(null);
        } catch (RuntimeException exception) {
            log.warn("首页 BFF 公告查询失败: {}", exception.getMessage());
            return null;
        }
    }

    private HomeDashboardResponse.AnnouncementCard toAnnouncementCard(AppAnnouncementResponse announcement) {
        return new HomeDashboardResponse.AnnouncementCard(announcement.id(), announcement.title(),
                announcement.typeText(), "/pages/announcement/detail?id=" + announcement.id());
    }

    private HomeDashboardResponse.InProgressRequest inProgressRequest(AuthenticatedUser user) {
        var request = serviceRequestMapper.homeRequest(user.userId());
        if (request == null) return null;
        String orderStatus = request.getOrderStatus();
        return new HomeDashboardResponse.InProgressRequest(request.getId(), request.getOrderNo(),
                request.getItemName() == null ? request.getTitle() : request.getItemName(), request.getStatus(),
                request.getSubmittedAt() == null ? null : request.getSubmittedAt().toString(),
                RequestBusinessView.flowType(request), RequestBusinessView.status(request, orderStatus),
                RequestBusinessView.label(request, orderStatus), RequestBusinessView.actions(request, orderStatus, false),
                request.getDueAt());
    }
}
