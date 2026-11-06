package com.studenthub.modules.study;

import com.studenthub.common.Result;
import com.studenthub.modules.identity.security.CurrentUserProvider;
import com.studenthub.modules.study.StudyDtos.*;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/api/app/study")
@RequiredArgsConstructor
@Tag(name="App-考试复习与复盘",description="教务考试查询→本地复习计划→空教室查询→考后复盘；不写回学校、不预约教室")
public class AppStudyController {
    private final CurrentUserProvider users;
    private final StudyService service;
    @ExceptionHandler(org.springframework.http.converter.HttpMessageNotReadableException.class)
    public org.springframework.http.ResponseEntity<Result<Void>> invalidJson() {
        return org.springframework.http.ResponseEntity.badRequest().body(Result.failed("COMMON_400", "请求体格式或日期时间不合法"));
    }
    private Long user() { return users.requireCurrentUser().userId(); }

    @GetMapping("/exams") @Operation(summary="读取学校考试并保存当前账号快照，返回可关联的考试ID及标准化时间")
    public Result<ExamList> exams(@RequestParam(required=false) String semesterCode,@RequestParam(required=false) String round) {
        return Result.success(service.exams(user(),semesterCode,round));
    }
    @GetMapping("/exams/{id}") @Operation(summary="查看已读取的考试快照，不发起学校请求")
    public Result<ExamView> exam(@PathVariable Long id) { return Result.success(service.exam(user(),id)); }
    @PostMapping("/plans") @Operation(summary="从考试创建复习计划，同一用户考试最多一份，clientRequestId保证重试幂等")
    public Result<PlanDetail> create(@Valid @RequestBody CreatePlan request) { return Result.success(service.createPlan(user(),request)); }
    @GetMapping("/plans") @Operation(summary="分页查询当前教务账号的复习计划，不依赖学校在线会话")
    public Result<Page<PlanView>> plans(@RequestParam(required=false) String state,@RequestParam(defaultValue="1") int page,@RequestParam(defaultValue="20") int pageSize) {
        return Result.success(service.plans(user(),state,page,pageSize));
    }
    @GetMapping("/plans/{id}") @Operation(summary="计划详情、学习时段、完成率和复盘")
    public Result<PlanDetail> detail(@PathVariable Long id) { return Result.success(service.detail(user(),id)); }
    @PutMapping("/plans/{id}") @Operation(summary="修改计划或完成/取消；expectedVersion防止覆盖其他修改")
    public Result<PlanDetail> update(@PathVariable Long id,@Valid @RequestBody UpdatePlan request) { return Result.success(service.updatePlan(user(),id,request)); }
    @PostMapping("/plans/{id}/sync-exam") @Operation(summary="重新读取该计划对应学期轮次的考试，可能命中学校查询缓存")
    public Result<PlanDetail> sync(@PathVariable Long id) { return Result.success(service.syncExam(user(),id)); }
    @PostMapping("/plans/{id}/sessions") @Operation(summary="新增学习时段；教室查询学期、校区、教学周和小节由学生确认，可稍后补充")
    public Result<SessionView> addSession(@PathVariable Long id,@Valid @RequestBody CreateSession request) { return Result.success(service.createSession(user(),id,request)); }
    @PutMapping("/plans/{id}/sessions/{sessionId}") @Operation(summary="修改待执行学习时段及教室查询参数")
    public Result<SessionView> editSession(@PathVariable Long id,@PathVariable Long sessionId,@Valid @RequestBody UpdateSession request) { return Result.success(service.updateSession(user(),id,sessionId,request)); }
    @PutMapping("/plans/{id}/sessions/{sessionId}/state") @Operation(summary="完成、取消或恢复学习时段；完成须填写实际分钟数")
    public Result<SessionView> sessionState(@PathVariable Long id,@PathVariable Long sessionId,@Valid @RequestBody SessionState request) { return Result.success(service.sessionState(user(),id,sessionId,request)); }
    @GetMapping("/plans/{id}/sessions/{sessionId}/classroom-context") @Operation(summary="去自习的预填参数及缺失字段；不猜测日期到教学周/小节的映射")
    public Result<RoomContext> context(@PathVariable Long id,@PathVariable Long sessionId) { return Result.success(service.roomContext(user(),id,sessionId)); }
    @GetMapping("/plans/{id}/sessions/{sessionId}/classrooms") @Operation(summary="按学习时段已确认的参数查询空教室；仅无排课，不保证开放")
    public Result<SessionRooms> rooms(@PathVariable Long id,@PathVariable Long sessionId,
            @RequestParam(required=false) String buildingId,@RequestParam(required=false) String roomType,
            @RequestParam(required=false) Integer minCapacity,@RequestParam(defaultValue="1") int page,@RequestParam(defaultValue="20") int pageSize) {
        return Result.success(service.rooms(user(),id,sessionId,buildingId,roomType,minCapacity,page,pageSize));
    }
    @GetMapping("/plans/{id}/review") @Operation(summary="查看复盘；尚未填写时data=null")
    public Result<ReviewView> review(@PathVariable Long id) { return Result.success(service.review(user(),id)); }
    @PutMapping("/plans/{id}/review") @Operation(summary="保存考后复盘，首次expectedVersion=0，后续使用返回版本；未知时间须确认考试已结束")
    public Result<ReviewView> putReview(@PathVariable Long id,@Valid @RequestBody PutReview request) { return Result.success(service.putReview(user(),id,request)); }
    @GetMapping("/todos") @Operation(summary="学习时段待办和考后复盘待办，分页；动态计算并去重，不发送后台推送")
    public Result<Page<Todo>> todos(@RequestParam(defaultValue="1") int page,@RequestParam(defaultValue="20") int pageSize) { return Result.success(service.todos(user(),page,pageSize)); }
}
