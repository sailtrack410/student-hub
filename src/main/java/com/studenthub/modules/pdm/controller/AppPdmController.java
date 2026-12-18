package com.studenthub.modules.pdm.controller;

import com.fasterxml.jackson.databind.JsonNode;
import com.studenthub.common.Result;
import com.studenthub.modules.identity.security.CurrentUserProvider;
import com.studenthub.modules.pdm.controller.dto.PdmResponses.*;
import com.studenthub.modules.pdm.service.PdmService;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/api/app/pdm")
@Tag(name="App-PDM成长", description="导入 PDM 链接与只读成长数据；不进行本人身份认证；通知已读仅记录在码上办")
@RequiredArgsConstructor
public class AppPdmController {
    private final CurrentUserProvider user;
    private final PdmService service;
    private Long id() { return user.requireCurrentUser().userId(); }
    @PostMapping("/import") @Operation(summary="导入链接；不同账号替换需 replace=true")
    public Result<Connection> importLink(@Valid @RequestBody ImportRequest request) { return Result.success(service.importLink(id(), request)); }
    @GetMapping("/connection") @Operation(summary="连接状态和连接账号；expiresAt 未知时为 null")
    public Result<Connection> connection() { return Result.success(service.connection(id())); }
    @DeleteMapping("/connection") @Operation(summary="解除本地连接并删除托管凭证，不退出学校账号")
    public Result<Void> disconnect() { service.disconnect(id()); return Result.success(); }
    @PostMapping("/sync") @Operation(summary="强制从学校同步资料、导师、待办、通知及学分摘要")
    public Result<Data<Overview>> sync() { return Result.success(service.overview(id(), true)); }
    @GetMapping("/overview") @Operation(summary="首页成长卡片与成长概览")
    public Result<Data<Overview>> overview(@RequestParam(defaultValue="false") boolean refresh) { return Result.success(service.overview(id(), refresh)); }
    @GetMapping("/todos") @Operation(summary="我的待办；阅读通知不会完成待办")
    public Result<Data<Tasks>> todos(@RequestParam(defaultValue="false") boolean refresh) { return Result.success(service.todos(id(), refresh)); }
    @GetMapping("/notifications") @Operation(summary="PDM通知与当前连接账号的未读数量")
    public Result<Data<Notices>> notifications(@RequestParam(defaultValue="false") boolean refresh) { return Result.success(service.notifications(id(), refresh)); }
    @GetMapping("/notifications/{notificationId}") @Operation(summary="通知详情；读取不会自动标记已读")
    public Result<Notice> notice(@PathVariable String notificationId) { return Result.success(service.notice(id(), notificationId)); }
    @PostMapping("/notifications/{notificationId}/read") @Operation(summary="本地标记通知已读，不回写PDM")
    public Result<Void> read(@PathVariable String notificationId) { service.markRead(id(), notificationId); return Result.success(); }
    @GetMapping("/records") @Operation(summary="日/月/周目标总结列表，period=DAY/WEEK/MONTH")
    public Result<Data<Records>> records(@RequestParam(defaultValue="WEEK") String period, @RequestParam(required=false) Integer page,
            @RequestParam(required=false) Integer pageSize, @RequestParam(required=false) String startDate, @RequestParam(required=false) String endDate) {
        return Result.success(service.records(id(), period, page, pageSize, startDate, endDate));
    }
    @GetMapping("/records/{recordId}") @Operation(summary="当前连接列表中已返回的记录详情与导师评价，kind=PLAN/SUMMARY")
    public Result<Data<JsonNode>> record(@PathVariable String recordId, @RequestParam(defaultValue="WEEK") String period,
            @RequestParam(defaultValue="SUMMARY") String kind) { return Result.success(service.record(id(), recordId, period, kind)); }
    @GetMapping("/term-options") @Operation(summary="学校学年学期选项")
    public Result<Data<JsonNode>> termOptions() { return Result.success(service.termOptions(id())); }
    @GetMapping("/term-goal") @Operation(summary="学期目标；缺省使用连接账号当前学期；学校无目标时content=null")
    public Result<Data<JsonNode>> termGoal(@RequestParam(required=false) String academicYear, @RequestParam(required=false) String termType) {
        return Result.success(service.termGoal(id(), academicYear, termType));
    }
    @GetMapping("/achievements") @Operation(summary="能力、成果、学分、毕业进度、就业及CAP项目")
    public Result<Data<Achievements>> achievements() { return Result.success(service.achievements(id())); }
}
