package com.studenthub.modules.pdm.controller.dto;

import com.fasterxml.jackson.annotation.JsonProperty;
import com.fasterxml.jackson.databind.JsonNode;
import io.swagger.v3.oas.annotations.media.Schema;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import java.time.Instant;
import java.util.*;

public final class PdmResponses {
    private PdmResponses() { }
    public record ImportRequest(@NotBlank(message="请粘贴 PDM 链接") @Size(max=8192, message="PDM 链接过长")
                                @JsonProperty(access=JsonProperty.Access.WRITE_ONLY)
                                @Schema(description="完整 PDM 学生链接，仅用于导入", accessMode=Schema.AccessMode.WRITE_ONLY) String url,
                                boolean replace) {
        @Override public String toString() { return "PdmImportRequest[url=redacted,replace=" + replace + "]"; }
    }
    public record Profile(String pdmUserId, String studentNo, String name, String className, String gradeNo,
                          String academicYear, String academicYearName, String term, boolean graduated) { }
    public record Connection(String status, String source, Profile account, boolean identityVerified,
                             Instant connectedAt, Instant lastValidatedAt, Instant lastSyncedAt, Instant expiresAt) { }
    public record Data<T>(String source, Instant syncedAt, T content) { }
    public record Action(String target, Map<String,String> parameters) { }
    public record Task(String id, String upstreamId, String title, String description, String type, String businessId,
                       String status, String priority, String dueDate, String createdAt, Action action) { }
    public record Notice(String id, String upstreamId, String title, String description, String type, String businessId,
                         boolean read, String upstreamReadState, String priority, String createdAt, Action action) { }
    public record Tasks(int pendingCount, int completedCount, List<Task> items) { }
    public record Notices(int unreadCount, String readScope, List<Notice> items) { }
    public record Mentor(String tutorNo, String name, String avatar) { }
    public enum MentorStatus { BOUND, UNBOUND, UNAVAILABLE }
    public enum MentorReviewsStatus { AVAILABLE, EMPTY, UNAVAILABLE, NOT_SUPPORTED }
    public record Overview(Connection connection, Mentor mentor, Tasks todos, Notices notifications, JsonNode credits,
                           MentorStatus mentorStatus) { }
    public record Records(String period, int page, int pageSize, long total, List<JsonNode> items) { }
    public record Achievements(JsonNode credits, JsonNode abilities, JsonNode statistics, JsonNode assessment,
                               JsonNode graduation, JsonNode employment, JsonNode capProjects) { }
}
