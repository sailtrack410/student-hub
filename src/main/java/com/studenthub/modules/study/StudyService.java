package com.studenthub.modules.study;

import com.baomidou.mybatisplus.core.toolkit.IdWorker;
import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.studenthub.common.ErrorCode;
import com.studenthub.exception.BusinessException;
import com.studenthub.integration.jw.query.KingosoftExamClient.Exam;
import com.studenthub.modules.jwauth.mapper.JwBindingMapper;
import com.studenthub.modules.jwquery.service.JwReadQueryService;
import com.studenthub.modules.study.StudyDtos.*;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Timestamp;
import java.time.*;
import java.util.*;

@Service
public class StudyService {
    private final JdbcTemplate jdbc;
    private final JwReadQueryService school;
    private final JwBindingMapper bindings;
    private final ObjectMapper json;
    private final Clock clock;

    public StudyService(JdbcTemplate jdbc, JwReadQueryService school, JwBindingMapper bindings,
                        ObjectMapper json, @Qualifier("studyClock") Clock clock) {
        this.jdbc = jdbc; this.school = school; this.bindings = bindings; this.json = json; this.clock = clock;
    }

    // Remote reads occur before writes; an upstream failure cannot mark saved exams as missing.
    @Transactional
    public ExamList exams(Long user, String semester, String round) {
        jdbc.query("SELECT id FROM jw_binding WHERE user_id=? AND deleted=0 FOR UPDATE", (rs,n)->rs.getLong(1), user);
        String account = account(user);
        if (account == null) throw new BusinessException(ErrorCode.JW_SESSION_EXPIRED);
        var report = school.examReport(user, semester, round);
        if (!Objects.equals(account, account(user))) throw conflict("教务账号已切换，请重新查询");
        if (report.semesterCode() == null || report.round() == null) {
            return new ExamList(report.semesterCode(), report.semesterName(), report.round(), report.roundName(),
                    report.message(), report.syncedAt(), List.of());
        }
        String seen = UUID.randomUUID().toString();
        Map<String, List<Exam>> groups = new LinkedHashMap<>();
        for (Exam e : report.exams()) groups.computeIfAbsent(baseKey(e), ignored -> new ArrayList<>()).add(e);
        List<Long> ids = new ArrayList<>();
        for (var group : groups.entrySet()) {
            var unique = new LinkedHashSet<>(group.getValue());
            for (Exam e : unique) {
                // One course can have multiple exams in a round. Never collapse distinct exam rows.
                String discriminator = unique.size() == 1 ? "" : "|" + digest(encode(e));
                String key = digest(encode(List.of(report.semesterCode(), report.round(), group.getKey(), discriminator)));
                var existing = jdbc.query("SELECT id FROM study_exam_snapshot WHERE user_id=? AND account_key=? AND exam_key=?",
                        (rs, n) -> rs.getLong(1), user, account, key);
                Long id = existing.isEmpty() ? IdWorker.getId() : existing.get(0);
                var interval = StudyTime.parse(e.examDate(), e.examTime());
                if (existing.isEmpty()) {
                    try {
                        jdbc.update("INSERT INTO study_exam_snapshot(id,user_id,account_key,exam_key,semester_code,semester_name,round_code,round_name,course_code,course_name,exam_date,exam_time,location,seat_no,exam_type,starts_at,ends_at,source_state,seen_token,synced_at) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,'AVAILABLE',?,?)",
                                id,user,account,key,report.semesterCode(),report.semesterName(),report.round(),report.roundName(),
                                e.courseCode(),e.courseName(),e.examDate(),e.examTime(),e.location(),e.seatNo(),e.examType(),
                                ts(interval.start()),ts(interval.end()),seen,ts(report.syncedAt()));
                    } catch (DuplicateKeyException ex) {
                        // Concurrent reads can insert the same school row; use the unique owner/account/exam key.
                        id = jdbc.queryForObject("SELECT id FROM study_exam_snapshot WHERE user_id=? AND account_key=? AND exam_key=?",Long.class,user,account,key);
                        updateExam(id,e,report.semesterName(),report.roundName(),interval,seen,report.syncedAt());
                    }
                } else updateExam(id,e,report.semesterName(),report.roundName(),interval,seen,report.syncedAt());
                ids.add(id);
            }
        }
        jdbc.update("UPDATE study_exam_snapshot SET source_state='SOURCE_MISSING' WHERE user_id=? AND account_key=? AND semester_code=? AND round_code=? AND seen_token<>?",
                user,account,report.semesterCode(),report.round(),seen);
        return new ExamList(report.semesterCode(),report.semesterName(),report.round(),report.roundName(),report.message(),report.syncedAt(),
                ids.stream().map(id -> exam(user,id,account)).toList());
    }

    private void updateExam(Long id, Exam e, String semesterName, String roundName, StudyTime.Interval time, String seen, Instant synced) {
        jdbc.update("UPDATE study_exam_snapshot SET semester_name=?,round_name=?,course_code=?,course_name=?,exam_date=?,exam_time=?,location=?,seat_no=?,exam_type=?,starts_at=?,ends_at=?,source_state='AVAILABLE',seen_token=?,synced_at=? WHERE id=?",
                semesterName,roundName,e.courseCode(),e.courseName(),e.examDate(),e.examTime(),e.location(),e.seatNo(),e.examType(),ts(time.start()),ts(time.end()),seen,ts(synced),id);
    }

    public ExamView exam(Long user, Long id) { return exam(user,id,account(user)); }
    private ExamView exam(Long user, Long id, String account) {
        var found = jdbc.query("SELECT e.*,(SELECT p.id FROM study_plan p WHERE p.exam_id=e.id AND p.user_id=e.user_id) linked_plan_id FROM study_exam_snapshot e WHERE e.id=? AND e.user_id=? AND e.account_key=?",
                (rs,n) -> examView(rs),id,user,account);
        if (found.isEmpty()) throw missing();
        return found.get(0);
    }
    private ExamView examView(ResultSet rs) throws SQLException {
        Instant start=instant(rs,"starts_at"),end=instant(rs,"ends_at");
        return new ExamView(rs.getLong("id"),rs.getString("semester_code"),rs.getString("semester_name"),rs.getString("round_code"),rs.getString("round_name"),
                rs.getString("course_code"),rs.getString("course_name"),rs.getString("exam_date"),rs.getString("exam_time"),rs.getString("location"),rs.getString("seat_no"),rs.getString("exam_type"),
                start,end,StudyTime.status(start,end,clock.instant()),rs.getString("source_state"),instant(rs,"synced_at"),rs.getObject("linked_plan_id",Long.class));
    }

    @Transactional
    public PlanDetail createPlan(Long user, CreatePlan request) {
        // Lock the owned exam to serialize retries and duplicate plans without blocking other users.
        ExamView exam = exam(user,request.examId());
        jdbc.queryForObject("SELECT id FROM study_exam_snapshot WHERE id=? FOR UPDATE",Long.class,exam.id());
        String hash=digest(encode(request));
        var prior=jdbc.query("SELECT id,request_hash FROM study_plan WHERE user_id=? AND request_key=?",(rs,n)->new String[]{rs.getString(1),rs.getString(2)},user,request.clientRequestId());
        if (!prior.isEmpty()) {
            if (!prior.get(0)[1].equals(hash)) throw conflict("同一请求标识已用于其他计划内容");
            return detail(user,Long.valueOf(prior.get(0)[0]));
        }
        if (jdbc.queryForObject("SELECT COUNT(*) FROM study_plan WHERE user_id=? AND exam_id=?",Integer.class,user,exam.id())>0) throw conflict("该考试已有复习计划，请打开现有计划");
        if (!"AVAILABLE".equals(exam.sourceState())) throw state("考试已不在学校当前列表中，请重新查询");
        if ("ENDED".equals(exam.timeStatus())) throw state("考试已结束，不能新建复习计划");
        Long id=IdWorker.getId(); Instant now=clock.instant();
        try {
            jdbc.update("INSERT INTO study_plan(id,user_id,exam_id,request_key,request_hash,title,target_score,note,state,version,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?,'ACTIVE',0,?,?)",
                    id,user,exam.id(),request.clientRequestId(),hash,request.title().trim(),request.targetScore(),request.note(),ts(now),ts(now));
        } catch (DuplicateKeyException ex) { throw conflict("该请求或考试已创建计划，请刷新列表"); }
        return detail(user,id);
    }

    private static final String PLAN_SCOPE = """
             FROM study_plan p JOIN study_exam_snapshot e ON e.id=p.exam_id AND e.user_id=p.user_id
             WHERE p.user_id=? AND e.account_key=?
            """;
    // e.id 由 examView 读取，计划 ID 同时用于关联考试和批量统计。
    private static final String PLAN_FIELDS = """
            SELECT e.*, p.id AS linked_plan_id, p.title, p.target_score, p.note, p.state, p.version,
                   p.created_at, p.updated_at,
                   EXISTS (SELECT 1 FROM study_review r WHERE r.plan_id=p.id AND r.user_id=p.user_id) AS reviewed
            """;
    private record PlanWithExam(PlanRow plan, ExamView exam, boolean reviewed) {}
    private record SessionStats(int total, int done, int cancelled, int minutes) {
        static final SessionStats EMPTY = new SessionStats(0, 0, 0, 0);
    }

    private PlanWithExam planWithExam(ResultSet rs, int row) throws SQLException {
        var exam = examView(rs);
        var plan = new PlanRow(exam.planId(), exam.id(), rs.getString("title"), rs.getBigDecimal("target_score"),
                rs.getString("note"), rs.getString("state"), rs.getInt("version"), instant(rs,"created_at"), instant(rs,"updated_at"));
        return new PlanWithExam(plan, exam, rs.getBoolean("reviewed"));
    }

    public Page<PlanView> plans(Long user, String state, int page, int size) {
        validatePage(page, size);
        if (state != null && !Set.of("ACTIVE", "COMPLETED", "CANCELLED").contains(state)) throw invalid("计划状态不合法");
        String scope = PLAN_SCOPE + (state == null ? "" : " AND p.state=?");
        List<Object> args = new ArrayList<>(Arrays.asList(user, account(user)));
        if (state != null) args.add(state);
        long total = Objects.requireNonNull(jdbc.queryForObject("SELECT COUNT(*)" + scope, Long.class, args.toArray()));
        int offset = (page - 1) * size;
        if (offset >= total) return new Page<>(page, size, total, List.of());
        args.add(size);
        args.add(offset);
        var rows = jdbc.query(PLAN_FIELDS + scope + " ORDER BY p.updated_at DESC, p.id DESC LIMIT ? OFFSET ?",
                this::planWithExam, args.toArray());
        var stats = sessionStats(user, rows.stream().map(row -> row.plan().id()).toList());
        return new Page<>(page, size, total, rows.stream().map(row -> planView(row.plan(), row.exam(),
                stats.getOrDefault(row.plan().id(), SessionStats.EMPTY), row.reviewed())).toList());
    }

    private Map<Long, SessionStats> sessionStats(Long user, List<Long> ids) {
        if (ids.isEmpty()) return Map.of();
        var totals = new HashMap<Long, SessionStats>();
        var named = new org.springframework.jdbc.core.namedparam.NamedParameterJdbcTemplate(jdbc);
        named.query("""
                SELECT plan_id, COUNT(*) AS session_count,
                       SUM(CASE WHEN state='COMPLETED' THEN 1 ELSE 0 END) AS done,
                       SUM(CASE WHEN state='CANCELLED' THEN 1 ELSE 0 END) AS cancelled,
                       SUM(CASE WHEN state='COMPLETED' THEN COALESCE(actual_minutes,0) ELSE 0 END) AS minutes
                  FROM study_session WHERE user_id=:user AND plan_id IN (:ids) GROUP BY plan_id
                """, Map.of("user", user, "ids", ids), rs -> {
            totals.put(rs.getLong("plan_id"), new SessionStats(rs.getInt("session_count"),
                    rs.getInt("done"), rs.getInt("cancelled"), rs.getInt("minutes")));
        });
        return totals;
    }

    public PlanDetail detail(Long user, Long id) {
        var rows = jdbc.query(PLAN_FIELDS + PLAN_SCOPE + " AND p.id=?", this::planWithExam, user, account(user), id);
        if (rows.isEmpty()) throw missing();
        var row = rows.get(0);
        var sessions = sessions(user, id);
        var review = readReview(user, id);
        int done = 0, cancelled = 0, minutes = 0;
        for (var session : sessions) {
            if ("COMPLETED".equals(session.state())) {
                done++;
                if (session.actualMinutes() != null) minutes += session.actualMinutes();
            } else if ("CANCELLED".equals(session.state())) {
                cancelled++;
            }
        }
        var stats = new SessionStats(sessions.size(), done, cancelled, minutes);
        return new PlanDetail(planView(row.plan(), row.exam(), stats, review != null), sessions, review);
    }
    @Transactional
    public PlanDetail updatePlan(Long user, Long id, UpdatePlan request) {
        var p=lockedPlan(user,id);
        if (request.expectedVersion()!=p.version()) throw conflict("计划已更新，请刷新");
        if ("COMPLETED".equals(request.state()) && count("SELECT COUNT(*) FROM study_session WHERE plan_id=? AND state='PLANNED'",id)>0) throw state("请先完成或取消剩余学习时段");
        if (!"ACTIVE".equals(p.state()) && !request.state().equals(p.state())) throw state("已完成或已取消的计划不能重新启用");
        if (jdbc.update("UPDATE study_plan SET title=?,target_score=?,note=?,state=?,version=version+1,updated_at=? WHERE id=? AND user_id=? AND version=?",
                request.title().trim(),request.targetScore(),request.note(),request.state(),ts(clock.instant()),id,user,request.expectedVersion())!=1) throw conflict("计划已更新，请刷新");
        if ("CANCELLED".equals(request.state())) jdbc.update("UPDATE study_session SET state='CANCELLED',version=version+1,updated_at=? WHERE plan_id=? AND user_id=? AND state='PLANNED'",ts(clock.instant()),id,user);
        return detail(user,id);
    }
    @Transactional
    public PlanDetail syncExam(Long user, Long id) {
        var p=owned(user,id); var e=exam(user,p.examId());
        exams(user,e.semesterCode(),e.round());
        return detail(user,id);
    }

    @Transactional
    public SessionView createSession(Long user, Long planId, CreateSession request) {
        var plan=lockedPlan(user,planId);String hash=digest(encode(request));
        var prior=jdbc.query("SELECT id,request_hash FROM study_session WHERE plan_id=? AND request_key=?",(rs,n)->new String[]{rs.getString(1),rs.getString(2)},planId,request.clientRequestId());
        if (!prior.isEmpty()) {
            if (!prior.get(0)[1].equals(hash)) throw conflict("同一请求标识已用于其他学习时段");
            return session(user,planId,Long.valueOf(prior.get(0)[0]));
        }
        active(plan); validateSchedule(user,plan,request.schedule());
        Long id=IdWorker.getId();Instant now=clock.instant();var s=request.schedule();
        jdbc.update("INSERT INTO study_session(id,plan_id,user_id,request_key,request_hash,title,study_date,start_time,end_time,starts_at,ends_at,campus_id,classroom_semester_code,teaching_week,sections,state,version,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,'PLANNED',0,?,?)",
                id,planId,user,request.clientRequestId(),hash,s.title().trim(),s.date(),s.startTime(),s.endTime(),ts(StudyTime.at(s.date(),s.startTime())),ts(StudyTime.at(s.date(),s.endTime())),
                s.campusId(),s.classroomSemesterCode(),s.teachingWeek(),normalizeSections(s.sections()),ts(now),ts(now));
        touch(planId); return session(user,planId,id);
    }
    @Transactional
    public SessionView updateSession(Long user, Long planId, Long id, UpdateSession request) {
        var plan=lockedPlan(user,planId);active(plan);var old=session(user,planId,id);
        if (!"PLANNED".equals(old.state())) throw state("仅未完成的学习时段可以修改");
        validateSchedule(user,plan,request.schedule());var s=request.schedule();
        int changed=jdbc.update("UPDATE study_session SET title=?,study_date=?,start_time=?,end_time=?,starts_at=?,ends_at=?,campus_id=?,classroom_semester_code=?,teaching_week=?,sections=?,version=version+1,updated_at=? WHERE id=? AND user_id=? AND plan_id=? AND version=?",
                s.title().trim(),s.date(),s.startTime(),s.endTime(),ts(StudyTime.at(s.date(),s.startTime())),ts(StudyTime.at(s.date(),s.endTime())),s.campusId(),s.classroomSemesterCode(),s.teachingWeek(),normalizeSections(s.sections()),ts(clock.instant()),id,user,planId,request.expectedVersion());
        if (changed!=1) throw conflict("学习时段已更新，请刷新");
        touch(planId); return session(user,planId,id);
    }
    @Transactional
    public SessionView sessionState(Long user, Long planId, Long id, SessionState request) {
        var plan=lockedPlan(user,planId);active(plan);var old=session(user,planId,id);
        if (old.version()!=request.expectedVersion()) throw conflict("学习时段已更新，请刷新");
        if ("COMPLETED".equals(request.state())) {
            if (request.actualMinutes()==null || request.actualMinutes()<1) throw invalid("完成学习时请填写实际学习分钟数");
            if (StudyTime.at(old.date(),old.startTime()).isAfter(clock.instant())) throw state("学习时段尚未开始，不能标记完成");
        } else if (request.actualMinutes()!=null) throw invalid("仅完成状态可填写实际学习分钟数");
        jdbc.update("UPDATE study_session SET state=?,actual_minutes=?,completed_at=?,version=version+1,updated_at=? WHERE id=? AND user_id=? AND plan_id=? AND version=?",
                request.state(),"COMPLETED".equals(request.state())?request.actualMinutes():null,"COMPLETED".equals(request.state())?ts(clock.instant()):null,ts(clock.instant()),id,user,planId,request.expectedVersion());
        touch(planId); return session(user,planId,id);
    }

    private void validateSchedule(Long user, PlanRow plan, SessionDraft s) {
        if (!s.endTime().isAfter(s.startTime()) || s.startTime().getSecond()!=0 || s.endTime().getSecond()!=0 || s.startTime().getNano()!=0 || s.endTime().getNano()!=0) throw invalid("学习时间须为同一天、精确到分钟，结束时间晚于开始时间");
        if (s.date().isBefore(LocalDate.now(clock.withZone(StudyTime.ZONE)))) throw invalid("不能安排过去日期的学习时段");
        var exam=exam(user,plan.examId());
        if (!"AVAILABLE".equals(exam.sourceState())) throw state("请先确认学校当前考试安排");
        if (exam.startsAt()!=null && StudyTime.at(s.date(),s.endTime()).isAfter(exam.startsAt())) throw invalid("复习时段不能晚于考试开始时间");
        if (s.sections()!=null) normalizeSections(s.sections());
        if (s.campusId()!=null && s.campusId().isBlank() || s.classroomSemesterCode()!=null && s.classroomSemesterCode().isBlank()) throw invalid("校区和学期未选择时应省略字段");
        if (s.campusId()!=null || s.classroomSemesterCode()!=null) {
            // Validate explicit school codes. Missing mapping is allowed for drafting a plan, not for querying rooms.
            var filters=school.classroomFilters(user,s.classroomSemesterCode(),s.campusId());
            if (s.classroomSemesterCode()!=null && !s.classroomSemesterCode().equals(filters.semesterCode()) || s.campusId()!=null && (filters.campus()==null || !s.campusId().equals(filters.campus().code()))) throw invalid("教室查询学期或校区不合法");
        }
    }
    public RoomContext roomContext(Long user, Long planId, Long sessionId) {
        owned(user,planId);var s=session(user,planId,sessionId);
        List<String> required=new ArrayList<>();
        if (s.classroomSemesterCode()==null) required.add("classroomSemesterCode");
        if (s.campusId()==null) required.add("campusId");
        if (s.teachingWeek()==null) required.add("teachingWeek");
        if (s.sections().isEmpty()) required.add("sections");
        return new RoomContext(planId,sessionId,s.date(),s.startTime(),s.endTime(),s.classroomSemesterCode(),s.campusId(),s.teachingWeek(),s.date().getDayOfWeek().getValue(),s.sections(),required.isEmpty(),List.copyOf(required),"USER_CONFIRMED");
    }
    public SessionRooms rooms(Long user, Long planId, Long sessionId, String building, String type, Integer capacity, int page, int size) {
        var p=owned(user,planId);active(p);var s=session(user,planId,sessionId);
        if (!"PLANNED".equals(s.state())) throw state("仅待执行的学习时段可查找自习教室");
        var ctx=roomContext(user,planId,sessionId);
        if (!ctx.queryReady()) throw new BusinessException(ErrorCode.STUDY_ROOM_CONTEXT_REQUIRED);
        var result=school.emptyClassrooms(user,ctx.semesterCode(),ctx.campusId(),building,ctx.week(),ctx.weekday(),join(ctx.sections()),type,capacity,false,page,size);
        return new SessionRooms(ctx,result);
    }

    @Transactional
    public ReviewView putReview(Long user, Long planId, PutReview request) {
        var p=lockedPlan(user,planId);if ("CANCELLED".equals(p.state())) throw state("已取消计划不再填写复盘");
        var e=exam(user,p.examId());String evidence;
        if ("AVAILABLE".equals(e.sourceState()) && e.endsAt()!=null) {
            if (clock.instant().isBefore(e.endsAt())) throw state("考试尚未结束，不能填写考后复盘");
            evidence="SCHOOL_TIME";
        } else {
            if (!request.examEndedConfirmed()) throw state("考试时间不明确或安排已变更，请确认考试已结束");
            evidence="USER_CONFIRMED";
        }
        var old=review(user,planId);Instant now=clock.instant();
        if (old==null) {
            if (request.expectedVersion()!=0) throw conflict("复盘版本已变化，请刷新");
            jdbc.update("INSERT INTO study_review(plan_id,user_id,summary,strengths,weaknesses,next_actions,self_rating,end_evidence,version,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?,1,?,?)",
                    planId,user,request.summary().trim(),request.strengths(),request.weaknesses().trim(),request.nextActions().trim(),request.selfRating(),evidence,ts(now),ts(now));
        } else if (jdbc.update("UPDATE study_review SET summary=?,strengths=?,weaknesses=?,next_actions=?,self_rating=?,end_evidence=?,version=version+1,updated_at=? WHERE plan_id=? AND user_id=? AND version=?",
                request.summary().trim(),request.strengths(),request.weaknesses().trim(),request.nextActions().trim(),request.selfRating(),evidence,ts(now),planId,user,request.expectedVersion())!=1) throw conflict("复盘已更新，请刷新");
        touch(planId);return review(user,planId);
    }
    public ReviewView review(Long user, Long planId) {
        owned(user,planId);
        return readReview(user, planId);
    }
    private ReviewView readReview(Long user, Long planId) {
        var list=jdbc.query("SELECT * FROM study_review WHERE plan_id=? AND user_id=?",(rs,n)->new ReviewView(rs.getLong("plan_id"),rs.getString("summary"),rs.getString("strengths"),rs.getString("weaknesses"),rs.getString("next_actions"),rs.getObject("self_rating",Integer.class),rs.getString("end_evidence"),rs.getInt("version"),instant(rs,"created_at"),instant(rs,"updated_at")),planId,user);
        return list.isEmpty()?null:list.get(0);
    }

    public Page<Todo> todos(Long user, int page, int size) {
        validatePage(page,size);String account=account(user);if (account==null) return new Page<>(page,size,0,List.of());
        Instant now=clock.instant();
        String union="SELECT CONCAT('session:',s.id) item_id,'STUDY_SESSION' item_type,p.id plan_id,s.id session_id,s.title title,s.starts_at due_at,CASE WHEN s.ends_at<? THEN 'OVERDUE' ELSE 'PENDING' END item_state,'STUDY_SESSION' target "
                +"FROM study_session s JOIN study_plan p ON p.id=s.plan_id JOIN study_exam_snapshot e ON e.id=p.exam_id WHERE p.user_id=? AND e.account_key=? AND p.state='ACTIVE' AND s.state='PLANNED' "
                +"UNION ALL SELECT CONCAT('review:',p.id),'EXAM_REVIEW',p.id,NULL,CONCAT(e.course_name,'：考后复盘'),e.ends_at,'PENDING','STUDY_REVIEW' "
                +"FROM study_plan p JOIN study_exam_snapshot e ON e.id=p.exam_id WHERE p.user_id=? AND e.account_key=? AND p.state<>'CANCELLED' AND e.source_state='AVAILABLE' AND e.ends_at<=? AND NOT EXISTS(SELECT 1 FROM study_review r WHERE r.plan_id=p.id)";
        Object[] args={ts(now),user,account,user,account,ts(now)};
        long total=Objects.requireNonNull(jdbc.queryForObject("SELECT COUNT(*) FROM ("+union+") t",Long.class,args));
        List<Object> paged=new ArrayList<>(Arrays.asList(args));paged.add(size);paged.add((page-1)*size);
        var items=jdbc.query("SELECT * FROM ("+union+") t ORDER BY due_at,item_id LIMIT ? OFFSET ?",(rs,n)->new Todo(rs.getString("item_id"),rs.getString("item_type"),rs.getLong("plan_id"),rs.getObject("session_id",Long.class),rs.getString("title"),instant(rs,"due_at"),rs.getString("item_state"),rs.getString("target")),paged.toArray());
        return new Page<>(page,size,total,items);
    }

    private PlanView planView(PlanRow p, ExamView e, SessionStats stats, boolean reviewed) {
        int eligible = stats.total() - stats.cancelled();
        String reviewStatus = reviewed ? "COMPLETED"
                : "CANCELLED".equals(p.state()) ? "DISABLED"
                : !"AVAILABLE".equals(e.sourceState()) ? "NEEDS_CONFIRMATION"
                : e.endsAt() == null ? "UNKNOWN"
                : clock.instant().isBefore(e.endsAt()) ? "NOT_DUE" : "PENDING";
        return new PlanView(p.id(), p.title(), p.targetScore(), p.note(), p.state(), p.version(), e,
                stats.total(), stats.done(), stats.cancelled(), eligible == 0 ? 0 : stats.done() * 100 / eligible,
                stats.minutes(), reviewStatus, p.createdAt(), p.updatedAt());
    }
    private List<SessionView> sessions(Long user,Long plan) {
        return jdbc.query("SELECT * FROM study_session WHERE user_id=? AND plan_id=? ORDER BY starts_at,id",(rs,n)->sessionView(rs),user,plan);
    }
    private SessionView session(Long user,Long plan,Long id) {
        var found=jdbc.query("SELECT * FROM study_session WHERE user_id=? AND plan_id=? AND id=?",(rs,n)->sessionView(rs),user,plan,id);
        if (found.isEmpty()) throw missing();return found.get(0);
    }
    private SessionView sessionView(ResultSet rs) throws SQLException {
        String sections=rs.getString("sections");
        return new SessionView(rs.getLong("id"),rs.getLong("plan_id"),rs.getString("title"),rs.getDate("study_date").toLocalDate(),rs.getTime("start_time").toLocalTime(),rs.getTime("end_time").toLocalTime(),rs.getString("campus_id"),rs.getString("classroom_semester_code"),rs.getObject("teaching_week",Integer.class),sections==null?List.of():JwReadQueryService.parseSections(sections),rs.getString("state"),rs.getObject("actual_minutes",Integer.class),rs.getInt("version"),instant(rs,"completed_at"),instant(rs,"created_at"),instant(rs,"updated_at"));
    }
    private record PlanRow(Long id,Long examId,String title,BigDecimal targetScore,String note,String state,int version,Instant createdAt,Instant updatedAt) {}
    private PlanRow owned(Long user,Long id) {
        var rows=jdbc.query("SELECT p.* FROM study_plan p JOIN study_exam_snapshot e ON e.id=p.exam_id WHERE p.id=? AND p.user_id=? AND e.account_key=?",
                (rs,n)->new PlanRow(rs.getLong("id"),rs.getLong("exam_id"),rs.getString("title"),rs.getBigDecimal("target_score"),rs.getString("note"),rs.getString("state"),rs.getInt("version"),instant(rs,"created_at"),instant(rs,"updated_at")),id,user,account(user));
        if (rows.isEmpty()) throw missing();return rows.get(0);
    }
    private PlanRow lockedPlan(Long user,Long id) {
        owned(user,id);jdbc.queryForObject("SELECT id FROM study_plan WHERE id=? FOR UPDATE",Long.class,id);return owned(user,id);
    }
    private String account(Long user) {
        var b=bindings.findByUserId(user);if (b==null||!"STUDENT".equals(b.getIdentityKind())||b.getSsoAccount()==null) return null;
        return digest(b.getId()+"|"+b.getSsoAccount());
    }
    private void active(PlanRow p) {if (!"ACTIVE".equals(p.state())) throw state("仅进行中的计划允许该操作");}
    private void touch(Long id) {jdbc.update("UPDATE study_plan SET version=version+1,updated_at=? WHERE id=?",ts(clock.instant()),id);}
    private long count(String sql,Long id) {return Objects.requireNonNull(jdbc.queryForObject(sql,Long.class,id));}
    private String encode(Object value) {try{return json.writeValueAsString(value);}catch(JsonProcessingException ex){throw new IllegalStateException(ex);}}
    private static String baseKey(Exam e) {return normalize(e.courseCode())+"|"+normalize(e.courseName())+"|"+normalize(e.examType());}
    private static String normalize(String s) {return s==null?"":s.trim().replaceAll("\\s+"," ");}
    private static String normalizeSections(String s) {return s==null||s.isBlank()?null:join(JwReadQueryService.parseSections(s));}
    private static String join(List<Integer> s) {return String.join(",",s.stream().map(String::valueOf).toList());}
    private static String digest(String value) {try{return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(value.getBytes(StandardCharsets.UTF_8)));}catch(Exception ex){throw new IllegalStateException(ex);}}
    private static Timestamp ts(Instant instant) {return instant==null?null:Timestamp.from(instant);}
    private static Instant instant(ResultSet rs,String col) throws SQLException {var t=rs.getTimestamp(col);return t==null?null:t.toInstant();}
    private static void validatePage(int page,int size) {if(page<1||page>100000||size<1||size>100)throw invalid("页码应为1至100000，每页应为1至100条");}
    private static BusinessException invalid(String m) {return new BusinessException(ErrorCode.INVALID_PARAMETER,m);}
    private static BusinessException state(String m) {return new BusinessException(ErrorCode.STUDY_STATE_INVALID,m);}
    private static BusinessException conflict(String m) {return new BusinessException(ErrorCode.STUDY_REQUEST_CONFLICT,m);}
    private static BusinessException missing() {return new BusinessException(ErrorCode.STUDY_NOT_FOUND);}
}
