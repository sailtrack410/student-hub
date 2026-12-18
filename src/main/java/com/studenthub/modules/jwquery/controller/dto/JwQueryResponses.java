package com.studenthub.modules.jwquery.controller.dto;

import com.studenthub.integration.jw.query.JwOption;
import com.studenthub.integration.jw.query.KingosoftExamClient.Exam;
import com.studenthub.integration.jw.query.KingosoftClassroomClient.Room;
import io.swagger.v3.oas.annotations.media.Schema;
import java.time.Instant;
import java.util.List;

public final class JwQueryResponses {
    private JwQueryResponses() { }
    @Schema(description="考试筛选条件；semesterCode=20260 表示 2026 学年第一学期，0/1 为学校学期码")
    public record ExamFilters(String semesterCode,String semesterName,List<JwOption> availableSemesters,
                              List<JwOption> availableRounds,String source,Instant syncedAt) { }
    @Schema(description="学生考试安排；日期、时间、地点保留学校原文")
    public record ExamReport(String semesterCode,String semesterName,String round,String roundName,
                             boolean isEmpty,int totalCount,List<Exam> exams,String role,String message,
                             String source,Instant syncedAt) { }
    @Schema(description="空教室筛选条件；楼栋属于所选校区，sectionNumbers 为可查询小节")
    public record ClassroomFilters(String semesterCode,String semesterName,List<JwOption> availableSemesters,
                                   JwOption campus,List<JwOption> campuses,List<JwOption> buildings,
                                   List<JwOption> roomTypes,List<Integer> sectionNumbers,String source,Instant syncedAt) { }
    @Schema(description="学校空闲教室查询；只说明指定日期节次没有排课，不保证现场可进入或可预约")
    public record ClassroomReport(String semesterCode,String semesterName,JwOption campus,JwOption building,
                                  int week,int weekday,List<Integer> sections,boolean allDayFree,
                                  int upstreamTotal,int excludedNonClassrooms,int total,int page,int pageSize,
                                  List<Room> rooms,String source,Instant syncedAt) { }
}
