package com.studenthub.modules.aichat.intent;

import java.time.LocalDate;

/** 意图分类结果：intent + 可选参数。 */
public record AiIntentMatch(
        AiIntent intent,
        /** 兼容旧调用的本周星期值 1~7；自然语言查询统一使用 date */
        Integer dayOfWeek,
        /** SCHEDULE_DAY 的目标日期，或 SCHEDULE_WEEK 的目标周锚点；相对周在分类时转换为日期 */
        LocalDate date,
        /** MY_REQUESTS 时的状态过滤：IN_PROGRESS / COMPLETED / null=全部 */
        String statusFilter,
        /** SERVICE_ACTION 时的服务项编码 */
        String itemCode,
        /** SERVICE_ACTION 时的服务项名称（提示词用） */
        String itemName) {

    public static AiIntentMatch fallback() {
        return new AiIntentMatch(AiIntent.FALLBACK, null, null, null, null, null);
    }

    public static AiIntentMatch scheduleDay(int dayOfWeek) {
        return new AiIntentMatch(AiIntent.SCHEDULE_DAY, dayOfWeek, null, null, null, null);
    }

    public static AiIntentMatch scheduleDate(LocalDate date) {
        return new AiIntentMatch(AiIntent.SCHEDULE_DAY, null, date, null, null, null);
    }

    public static AiIntentMatch scheduleWeek() {
        return new AiIntentMatch(AiIntent.SCHEDULE_WEEK, null, null, null, null, null);
    }

    public static AiIntentMatch scheduleWeek(LocalDate anchor) {
        return new AiIntentMatch(AiIntent.SCHEDULE_WEEK, null, anchor, null, null, null);
    }

    public static AiIntentMatch myRequests(String statusFilter) {
        return new AiIntentMatch(AiIntent.MY_REQUESTS, null, null, statusFilter, null, null);
    }

    public static AiIntentMatch serviceAction(String itemCode, String itemName) {
        return new AiIntentMatch(AiIntent.SERVICE_ACTION, null, null, null, itemCode, itemName);
    }

    public String knowledgeRouteCode() {
        if (intent == null) return "GENERAL";
        return switch (intent) {
            case SCHEDULE_DAY, SCHEDULE_WEEK -> "SCHEDULE";
            case MY_REQUESTS -> "MY_REQUESTS";
            case GRADES -> "GRADES";
            case SERVICE_ACTION -> itemCode == null ? "GENERAL" : itemCode;
            case FALLBACK -> "GENERAL";
        };
    }
}
