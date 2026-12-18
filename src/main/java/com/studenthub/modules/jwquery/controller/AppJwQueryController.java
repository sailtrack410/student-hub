package com.studenthub.modules.jwquery.controller;

import com.studenthub.common.Result;
import com.studenthub.modules.identity.security.CurrentUserProvider;
import com.studenthub.modules.jwquery.controller.dto.JwQueryResponses.*;
import com.studenthub.modules.jwquery.service.JwReadQueryService;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;
import lombok.RequiredArgsConstructor;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/api/app")
@Tag(name="App-学校考试与空闲教室",description="学生教务查询；复用当前用户教务会话，5 分钟缓存，失效返回 JW_401_02，上游故障返回 JW_502_01")
@RequiredArgsConstructor
public class AppJwQueryController {
    private final CurrentUserProvider currentUser;
    private final JwReadQueryService service;
    @GetMapping("/exams/filters")
    @Operation(summary="考试学期与轮次",description="semesterCode 可选，缺省取学校首个已发布学期",operationId="getExamFilters")
    public Result<ExamFilters> examFilters(@RequestParam(required=false) String semesterCode) {
        return Result.success(service.examFilters(currentUser.requireCurrentUser().userId(),semesterCode));
    }
    @GetMapping("/exams")
    @Operation(summary="查询学生考试安排",description="semesterCode、round 缺省取学校首个已发布选项；仅明确空态返回空列表，未知页面返回 502",operationId="getExamSchedule")
    public Result<ExamReport> exams(@RequestParam(required=false) String semesterCode,@RequestParam(required=false) String round) {
        return Result.success(service.examReport(currentUser.requireCurrentUser().userId(),semesterCode,round));
    }
    @GetMapping("/classrooms/filters")
    @Operation(summary="空教室筛选条件",description="semesterCode、campusId 可选；切换校区重新加载楼栋。学校校区码与平台 campusId 不同",operationId="getClassroomFilters")
    public Result<ClassroomFilters> classroomFilters(@RequestParam(required=false) String semesterCode,@RequestParam(required=false) String campusId) {
        return Result.success(service.classroomFilters(currentUser.requireCurrentUser().userId(),semesterCode,campusId));
    }
    @GetMapping("/classrooms/empty")
    @Operation(summary="查询空闲教室",description="week=1..53、weekday=1..7 必填；sections 如 1-2,3-4，缺省全部 12 小节。"
            +"roomType 使用筛选选项 code；minCapacity 为最小容量；includeNonClassrooms 缺省 false，排除场地、虚拟地点。"
            +"page 默认 1，pageSize 默认 20、最大 100。空闲仅表示指定节次无排课，不保证现场开放。",operationId="getEmptyClassrooms")
    public Result<ClassroomReport> empty(@RequestParam(required=false) String semesterCode,
            @RequestParam(required=false) String campusId,@RequestParam(required=false) String buildingId,
            @RequestParam(required=false) Integer week,@RequestParam(required=false) Integer weekday,
            @RequestParam(required=false) String sections,@RequestParam(required=false) String roomType,
            @RequestParam(required=false) Integer minCapacity,@RequestParam(defaultValue="false") boolean includeNonClassrooms,
            @RequestParam(required=false) Integer page,@RequestParam(required=false) Integer pageSize) {
        return Result.success(service.emptyClassrooms(currentUser.requireCurrentUser().userId(),semesterCode,campusId,
                buildingId,week,weekday,sections,roomType,minCapacity,includeNonClassrooms,page,pageSize));
    }
}
