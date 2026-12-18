package com.studenthub.modules.message.controller;

import com.studenthub.common.PageResult;
import com.studenthub.common.Result;
import com.studenthub.modules.identity.security.CurrentUserProvider;
import com.studenthub.modules.message.controller.dto.CategorySummaryResponse;
import com.studenthub.modules.message.controller.dto.InboxItemResponse;
import com.studenthub.modules.message.service.InboxService;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;
import lombok.RequiredArgsConstructor;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/api/app/messages")
@Tag(name = "小程序-统一收件箱", description = "系统通知/私信/AI 会话三路聚合的收件箱流")
@RequiredArgsConstructor
public class AppInboxController {

    private final InboxService inboxService;
    private final CurrentUserProvider currentUserProvider;

    @org.springframework.web.bind.annotation.PostMapping("/read-all")
    @Operation(summary = "全部消息已读", description = "将本人流程通知、互动提醒及全部收到的私信统一标记已读，返回最新未读汇总。")
    public Result<CategorySummaryResponse> markAllRead() {
        return Result.success(inboxService.markAllRead(currentUserProvider.requireCurrentUser()));
    }

    @GetMapping("/inbox")
    @Operation(summary = "统一会话收件箱流", description = "三路会话源（流程通知折叠 1 条/私信按对端/AI 会话按条）聚合为扁平流，"
            + "按最后消息时间倒序分页；lastTime 为原始时间戳，相对时间由前端渲染。", operationId = "inbox")
    public Result<PageResult<InboxItemResponse>> inbox(@RequestParam(defaultValue = "1") int pageNum,
                                                       @RequestParam(defaultValue = "20") int pageSize) {
        return Result.success(inboxService.inbox(currentUserProvider.requireCurrentUser(), pageNum, pageSize));
    }

    @GetMapping("/category-summary")
    @Operation(summary = "消息中心四大分类未读数聚合", description = "流程通知=非社区站内通知；互动=社区通知+私信；公告按本人已读回执计数；AI待办按本人未完成数单独返回，不计入未读总数。",
            operationId = "messageCategorySummary")
    public Result<CategorySummaryResponse> categorySummary() {
        return Result.success(inboxService.categorySummary(currentUserProvider.requireCurrentUser()));
    }
}
