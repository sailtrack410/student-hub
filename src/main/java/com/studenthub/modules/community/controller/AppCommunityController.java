package com.studenthub.modules.community.controller;

import com.studenthub.common.PageResult;
import com.studenthub.common.Result;
import com.studenthub.modules.community.controller.dto.*;
import com.studenthub.modules.community.service.CommunityModerationService;
import com.studenthub.modules.community.service.CommunityService;
import com.studenthub.modules.community.service.DirectMessageService;
import com.studenthub.modules.notification.service.NotificationService;
import com.studenthub.modules.identity.security.CurrentUserProvider;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.web.bind.annotation.*;

import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api/app/community")
@Tag(name = "小程序-校园社区", description = "帖子、评论、点赞、举报与私信")
@RequiredArgsConstructor
public class AppCommunityController {
    private final CommunityService communityService;
    private final CommunityModerationService communityModerationService;
    private final CurrentUserProvider currentUserProvider;
    private final DirectMessageService directMessageService;
    private final NotificationService notificationService;

    @GetMapping("/sections")
    @Operation(summary = "查询社区分区", operationId = "listCommunitySections")
    public Result<List<CommunitySectionResponse>> sections() {
        return Result.success(communityService.sections(currentUserProvider.requireCurrentUser().campusId()));
    }

    @GetMapping("/topics/hot")
    @Operation(summary = "查询热门话题", operationId = "listHotCommunityTopics")
    public Result<List<CommunityTopicResponse>> hotTopics() {
        return Result.success(communityService.hotTopics(currentUserProvider.requireCurrentUser().campusId()));
    }

    @GetMapping("/posts")
    @Operation(summary = "分页查询社区帖子", description = "sort=LATEST(默认,时间倒序)|HOT(点赞数→评论数→时间倒序)。", operationId = "pageCommunityPosts")
    public Result<PageResult<CommunityPostResponse>> posts(
            @RequestParam(required = false) Long sectionId,
            @RequestParam(required = false) String keyword,
            @RequestParam(defaultValue = "1") long pageNum,
            @RequestParam(defaultValue = "10") long pageSize,
            @RequestParam(required = false) String sort) {
        return Result.success(communityService.pagePosts(currentUserProvider.requireCurrentUser(), sectionId, keyword, pageNum, pageSize, sort));
    }

    @GetMapping("/posts/{postId}")
    @Operation(summary = "查询帖子详情和评论", operationId = "getCommunityPostDetail")
    public Result<CommunityPostDetailResponse> detail(@PathVariable Long postId,
            @RequestParam(defaultValue = "true") boolean includeComments) {
        return Result.success(communityService.detail(currentUserProvider.requireCurrentUser(), postId, includeComments));
    }

    @GetMapping("/posts/{postId}/comments")
    @Operation(summary = "分页查询顶层评论或指定评论的直接回复", operationId = "pageCommunityComments")
    public Result<PageResult<CommunityCommentResponse>> comments(@PathVariable Long postId,
            @RequestParam(required = false) Long parentCommentId,
            @RequestParam(defaultValue = "1") int pageNum,
            @RequestParam(defaultValue = "20") int pageSize,
            @RequestParam(defaultValue = "hot") String sort) {
        return Result.success(communityService.pageComments(currentUserProvider.requireCurrentUser(),
                postId, parentCommentId, pageNum, pageSize, sort));
    }

    @GetMapping("/posts/share/{slug}")
    @Operation(summary = "分享短链码解析帖子", operationId = "getCommunityPostByShareSlug")
    public Result<CommunityPostResponse> byShareSlug(@PathVariable String slug) {
        return Result.success(communityService.byShareSlug(currentUserProvider.requireCurrentUser(), slug));
    }

    @PostMapping("/posts")
    @Operation(summary = "发布社区帖子", operationId = "createCommunityPost")
    public Result<CommunityPostResponse> publish(@RequestBody @Valid CreateCommunityPostRequest request) {
        return Result.success(communityService.publish(currentUserProvider.requireCurrentUser(), request));
    }

    @PostMapping("/posts/{postId}/comments")
    @Operation(summary = "发表评论", operationId = "createCommunityComment")
    public Result<CommunityCommentResponse> comment(@PathVariable Long postId,
                                                    @RequestBody @Valid CreateCommunityCommentRequest request) {
        return Result.success(communityService.comment(currentUserProvider.requireCurrentUser(), postId, request));
    }

    @PostMapping("/posts/{postId}/like")
    @Operation(summary = "点赞或取消点赞帖子", operationId = "toggleCommunityPostLike")
    public Result<CommunityPostResponse> likePost(@PathVariable Long postId) {
        return Result.success(communityService.togglePostLike(currentUserProvider.requireCurrentUser(), postId));
    }

    @PostMapping("/comments/{commentId}/like")
    @Operation(summary = "点赞或取消点赞评论", operationId = "toggleCommunityCommentLike")
    public Result<CommunityCommentResponse> likeComment(@PathVariable Long commentId) {
        return Result.success(communityService.toggleCommentLike(currentUserProvider.requireCurrentUser(), commentId));
    }

    @PostMapping("/posts/{postId}/bookmark")
    @Operation(summary = "收藏或取消收藏帖子", description = "服务端权威存储（P1 服务端化），换设备登录后按账号恢复。",
            operationId = "toggleCommunityPostBookmark")
    public Result<Boolean> bookmarkPost(@PathVariable Long postId) {
        return Result.success(communityService.toggleBookmark(currentUserProvider.requireCurrentUser(), postId));
    }

    @PostMapping("/posts/{postId}/hide")
    @Operation(summary = "隐藏或取消隐藏帖子（不感兴趣）", description = "仅过滤本人信息流；分享、作者主页、搜索等入口不受影响。服务端权威存储。",
            operationId = "toggleCommunityPostHide")
    public Result<Boolean> hidePost(@PathVariable Long postId) {
        return Result.success(communityService.toggleHide(currentUserProvider.requireCurrentUser(), postId));
    }

    @GetMapping("/me/behaviors")
    @Operation(summary = "查询我的收藏/隐藏帖子 id 列表", description = "kind=BOOKMARK|HIDE；客户端登录后合并本机存量用。",
            operationId = "listMyCommunityBehaviorPostIds")
    public Result<List<Long>> myBehaviorPostIds(@RequestParam(defaultValue = "BOOKMARK") String kind) {
        return Result.success(communityService.listBehaviorPostIds(currentUserProvider.requireCurrentUser(), kind));
    }

    @GetMapping("/me/bookmarks")
    @Operation(summary = "我的收藏分页", description = "按收藏时间倒序；已删/下架帖子 removed=true，客户端展示失效态并提供清理操作。",
            operationId = "pageMyCommunityBookmarks")
    public Result<PageResult<CommunityBookmarkItemResponse>> myBookmarks(
            @RequestParam(defaultValue = "1") long pageNum,
            @RequestParam(defaultValue = "10") long pageSize) {
        return Result.success(communityService.pageBookmarks(currentUserProvider.requireCurrentUser(), pageNum, pageSize));
    }

    @GetMapping("/me/hidden")
    @Operation(summary = "已隐藏帖子分页", description = "按隐藏时间倒序；支持取消隐藏（清理操作）。",
            operationId = "pageMyCommunityHidden")
    public Result<PageResult<CommunityBookmarkItemResponse>> myHidden(
            @RequestParam(defaultValue = "1") long pageNum,
            @RequestParam(defaultValue = "10") long pageSize) {
        return Result.success(communityService.pageHidden(currentUserProvider.requireCurrentUser(), pageNum, pageSize));
    }

    @PostMapping("/comments/{commentId}/pin")
    @Operation(summary = "置顶或取消置顶作者评论", operationId = "pinCommunityComment")
    public Result<CommunityCommentResponse> pinComment(@PathVariable Long commentId) {
        return Result.success(communityService.pinComment(currentUserProvider.requireCurrentUser(), commentId));
    }

    @DeleteMapping("/posts/{postId}")
    @Operation(summary = "删除作者自己发布的帖子", description = "仅原作者可删；帖子与全部评论同步逻辑删除，因发帖获得的经验值按经验可回收原则自动扣减。",
            operationId = "deleteCommunityPost")
    public Result<Void> deletePost(@PathVariable Long postId) {
        communityService.deletePost(currentUserProvider.requireCurrentUser(), postId);
        return Result.success(null);
    }

    @DeleteMapping("/comments/{commentId}")
    @Operation(summary = "删除自己的评论", operationId = "deleteCommunityComment")
    public Result<Void> deleteComment(@PathVariable Long commentId) {
        communityService.deleteComment(currentUserProvider.requireCurrentUser(), commentId);
        return Result.success(null);
    }

    @PostMapping("/reports")
    @Operation(summary = "举报社区内容或用户", description = "支持举报帖子、评论、私信与用户；同一对象重复举报与每日次数超限会被拦截，举报时服务端保存内容快照以便追溯。", operationId = "createCommunityReport")
    public Result<Void> report(@RequestBody @Valid CreateCommunityReportRequest request) {
        communityModerationService.submitReport(currentUserProvider.requireCurrentUser(), request);
        return Result.success(null);
    }

    @GetMapping("/authors/{authorId}")
    @Operation(summary = "查看社区作者主页", operationId = "getCommunityAuthorProfile")
    public Result<CommunityAuthorProfileResponse> author(@PathVariable Long authorId) {
        return Result.success(communityService.authorProfile(currentUserProvider.requireCurrentUser(), authorId));
    }

    @PostMapping("/appeals")
    @Operation(summary = "提交内容申诉", description = "仅作者本人可对被隐藏/删除的帖子提交复核申请，进入人工复核队列。",
            operationId = "createCommunityAppeal")
    public Result<CommunityAppealResponse> appeal(@RequestBody @Valid CreateCommunityAppealRequest request) {
        return Result.success(communityModerationService.submitAppeal(
                currentUserProvider.requireCurrentUser(), request));
    }

    @GetMapping("/messages")
    @Operation(summary = "查询与用户的私信")
    public Result<List<DirectMessageResponse>> messages(@RequestParam Long withUserId) {
        return Result.success(directMessageService.conversation(currentUserProvider.requireCurrentUser(), withUserId));
    }

    @GetMapping("/unread-count")
    @Operation(summary = "查询社区未读数量")
    public Result<Long> unreadCount() {
        var user = currentUserProvider.requireCurrentUser();
        return Result.success(notificationService.unreadCount(user.userId(), true) + directMessageService.unreadCount(user));
    }

    @PostMapping("/messages/read")
    @Operation(summary = "标记私信已读")
    public Result<MessageReceiptResponse> markMessagesRead(
            @RequestParam Long withUserId,
            @RequestBody(required = false) MarkReadRequest request) {
        return Result.success(directMessageService.markRead(
                currentUserProvider.requireCurrentUser(), withUserId,
                request == null ? null : request.messageIds()));
    }

    @PostMapping("/messages/delivered")
    @Operation(summary = "批量标记私信送达")
    public Result<MessageReceiptResponse> markDelivered(@RequestBody @Valid MarkDeliveredRequest request) {
        return Result.success(directMessageService.markDelivered(
                currentUserProvider.requireCurrentUser(), request.messageIds()));
    }

    @GetMapping("/presence")
    @Operation(summary = "批量查询在线状态")
    public Result<List<Map<String, Object>>> presence(@RequestParam String userIds) {
        var user = currentUserProvider.requireCurrentUser();
        List<Map<String, Object>> result = java.util.Arrays.stream(userIds.split(","))
                .map(String::trim).filter(s -> s.matches("\\d+")).limit(50)
                .map(Long::valueOf).map(id -> {
                    boolean allowed = id.equals(user.userId()) || directMessageService.canContact(user, id);
                    boolean online = allowed && directMessageService.isOnline(id);
                    Map<String, Object> row = new java.util.LinkedHashMap<>();
                    row.put("userId", id);
                    row.put("online", online);
                    row.put("lastSeenAt", online || !allowed ? null : directMessageService.lastSeenAt(id));
                    return row;
                }).toList();
        return Result.success(result);
    }

    @GetMapping("/messages/contacts")
    @Operation(summary = "查询私信会话列表")
    public Result<List<DirectConversationResponse>> messageContacts() {
        return Result.success(directMessageService.contacts(currentUserProvider.requireCurrentUser()));
    }

    @PostMapping("/messages")
    @Operation(summary = "发送私信")
    public Result<DirectMessageResponse> sendMessage(@RequestBody @Valid SendDirectMessageRequest request) {
        return Result.success(directMessageService.send(currentUserProvider.requireCurrentUser(), request));
    }
}
