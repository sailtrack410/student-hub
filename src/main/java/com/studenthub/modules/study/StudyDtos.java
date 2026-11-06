package com.studenthub.modules.study;

import com.studenthub.modules.jwquery.controller.dto.JwQueryResponses.ClassroomReport;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.math.BigDecimal;
import java.time.*;
import java.util.List;

public final class StudyDtos {
    private StudyDtos() {}
    public record Page<T>(int page, int pageSize, long total, List<T> items) {}
    public record ExamView(Long id, String semesterCode, String semesterName, String round, String roundName,
            String courseCode, String courseName, String examDate, String examTime, String location,
            String seatNo, String examType, Instant startsAt, Instant endsAt, String timeStatus,
            String sourceState, Instant syncedAt, Long planId) {}
    public record ExamList(String semesterCode, String semesterName, String round, String roundName,
            String message, Instant syncedAt, List<ExamView> exams) {}
    public record CreatePlan(@NotBlank @Pattern(regexp="[A-Za-z0-9_-]{1,64}") String clientRequestId,
            @NotNull @Positive Long examId, @NotBlank @Size(max=200) String title,
            @DecimalMin("0") @DecimalMax("100") @Digits(integer=3,fraction=2) BigDecimal targetScore, @Size(max=4000) String note) {}
    public record UpdatePlan(@NotNull @PositiveOrZero Integer expectedVersion,
            @NotBlank @Size(max=200) String title, @DecimalMin("0") @DecimalMax("100") @Digits(integer=3,fraction=2) BigDecimal targetScore,
            @Size(max=4000) String note, @NotBlank @Pattern(regexp="ACTIVE|COMPLETED|CANCELLED") String state) {}
    public record PlanView(Long id, String title, BigDecimal targetScore, String note, String state,
            int version, ExamView exam, int sessionCount, int completedSessionCount, int cancelledSessionCount,
            int completionPercent, int actualMinutes, String reviewStatus, Instant createdAt, Instant updatedAt) {}
    public record PlanDetail(PlanView plan, List<SessionView> sessions, ReviewView review) {}
    public record SessionDraft(@NotBlank @Size(max=200) String title, @NotNull LocalDate date,
            @NotNull LocalTime startTime, @NotNull LocalTime endTime,
            @Size(max=64) String campusId, @Size(max=64) String classroomSemesterCode,
            @Min(1) @Max(53) Integer teachingWeek, @Size(max=100) String sections) {}
    public record CreateSession(@NotBlank @Pattern(regexp="[A-Za-z0-9_-]{1,64}") String clientRequestId,
            @NotNull @Valid SessionDraft schedule) {}
    public record UpdateSession(@NotNull @PositiveOrZero Integer expectedVersion,
            @NotNull @Valid SessionDraft schedule) {}
    public record SessionState(@NotNull @PositiveOrZero Integer expectedVersion,
            @NotBlank @Pattern(regexp="PLANNED|COMPLETED|CANCELLED") String state,
            @Min(0) @Max(1440) Integer actualMinutes) {}
    public record SessionView(Long id, Long planId, String title, LocalDate date, LocalTime startTime,
            LocalTime endTime, String campusId, String classroomSemesterCode, Integer teachingWeek,
            List<Integer> sections, String state, Integer actualMinutes, int version,
            Instant completedAt, Instant createdAt, Instant updatedAt) {}
    public record RoomContext(Long planId, Long sessionId, LocalDate date, LocalTime startTime, LocalTime endTime,
            String semesterCode, String campusId, Integer week, int weekday, List<Integer> sections,
            boolean queryReady, List<String> requiredFields, String mappingSource) {}
    public record SessionRooms(RoomContext context, ClassroomReport result) {}
    public record PutReview(@NotNull @PositiveOrZero Integer expectedVersion,
            @NotBlank @Size(max=4000) String summary, @Size(max=4000) String strengths,
            @NotBlank @Size(max=4000) String weaknesses, @NotBlank @Size(max=4000) String nextActions,
            @Min(0) @Max(100) Integer selfRating, boolean examEndedConfirmed) {}
    public record ReviewView(Long planId, String summary, String strengths, String weaknesses, String nextActions,
            Integer selfRating, String endEvidence, int version, Instant createdAt, Instant updatedAt) {}
    public record Todo(String id, String type, Long planId, Long sessionId, String title,
            Instant dueAt, String state, String target) {}
}
