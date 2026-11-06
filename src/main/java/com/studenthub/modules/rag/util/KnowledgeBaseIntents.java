package com.studenthub.modules.rag.util;

import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.ObjectMapper;

import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;

/** Routing labels shared by knowledge-base administration and AI retrieval. */
public final class KnowledgeBaseIntents {
    public static final String GENERAL = "GENERAL";
    public static final String ALL = "ALL";
    public static final String CODE_PATTERN = "^(GENERAL|ALL|SCHEDULE|GRADES|MY_REQUESTS|AFFAIR-LEAVE|REPAIR-DORM|REPAIR-PUBLIC|CERT-ENROLL|AFFAIR-VENUE|GUIDE-CONSULT)$";

    private static final ObjectMapper MAPPER = new ObjectMapper();
    private static final Set<String> CODES = Set.of(
            GENERAL, ALL, "SCHEDULE", "GRADES", "MY_REQUESTS", "AFFAIR-LEAVE", "REPAIR-DORM",
            "REPAIR-PUBLIC", "CERT-ENROLL", "AFFAIR-VENUE", "GUIDE-CONSULT");

    private KnowledgeBaseIntents() { }

    public static List<Option> options() {
        return List.of(
                new Option(GENERAL, "通用校园咨询"),
                new Option(ALL, "全部意图"),
                new Option("SCHEDULE", "课表与校历"),
                new Option("GRADES", "成绩与绩点"),
                new Option("MY_REQUESTS", "申请与工单进度"),
                new Option("AFFAIR-LEAVE", "请假流程"),
                new Option("REPAIR-DORM", "宿舍报修"),
                new Option("REPAIR-PUBLIC", "教室与公共区域报修"),
                new Option("CERT-ENROLL", "在读证明"),
                new Option("AFFAIR-VENUE", "活动场地"),
                new Option("GUIDE-CONSULT", "校园事务咨询"));
    }

    public static String serialize(List<String> codes) {
        LinkedHashSet<String> normalized = new LinkedHashSet<>();
        if (codes != null) {
            for (String code : codes) {
                if (code == null || !CODES.contains(code)) {
                    throw new IllegalArgumentException("知识库适用意图无效");
                }
                normalized.add(code);
            }
        }
        if (normalized.isEmpty()) normalized.add(GENERAL);
        try {
            return MAPPER.writeValueAsString(List.copyOf(normalized));
        } catch (Exception exception) {
            throw new IllegalStateException("知识库适用意图序列化失败", exception);
        }
    }

    public static List<String> parse(String json) {
        if (json == null || json.isBlank()) return List.of(GENERAL);
        try {
            List<String> parsed = MAPPER.readValue(json, new TypeReference<>() { });
            LinkedHashSet<String> normalized = new LinkedHashSet<>();
            for (String code : parsed) {
                if (CODES.contains(code)) normalized.add(code);
            }
            return normalized.isEmpty() ? List.of(GENERAL) : List.copyOf(normalized);
        } catch (Exception exception) {
            return List.of(GENERAL);
        }
    }

    public static boolean matches(String json, String routeCode) {
        String route = CODES.contains(routeCode) ? routeCode : GENERAL;
        List<String> codes = parse(json);
        return codes.contains(ALL) || codes.contains(route);
    }

    public record Option(String code, String label) { }
}
