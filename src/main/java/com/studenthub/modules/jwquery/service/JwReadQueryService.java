package com.studenthub.modules.jwquery.service;

import com.studenthub.common.ErrorCode;
import com.studenthub.exception.BusinessException;
import com.studenthub.integration.jw.query.*;
import com.studenthub.modules.jwquery.controller.dto.JwQueryResponses.*;
import com.studenthub.modules.jwauth.entity.JwBindingEntity;
import com.studenthub.modules.jwauth.mapper.JwBindingMapper;
import com.studenthub.modules.jwauth.security.JwSessionStore;
import org.springframework.stereotype.Service;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.time.*;
import java.util.*;
import java.util.function.Supplier;
import java.util.stream.IntStream;

@Service
public class JwReadQueryService {
    private static final String SOURCE="KINGOSOFT";
    private static final List<Integer> ALL_SECTIONS=IntStream.rangeClosed(1,12).boxed().toList();
    private static final long TTL=Duration.ofMinutes(5).toMillis();
    private static final int CACHE_LIMIT=500;
    private final JwBindingMapper bindings;
    private final JwSessionStore sessions;
    private final KingosoftExamClient exams;
    private final KingosoftClassroomClient classrooms;
    private final Map<String,Cached> cache=new LinkedHashMap<>(16,.75f,true);
    private final Object[] locks=IntStream.range(0,64).mapToObj(i->new Object()).toArray();

    public JwReadQueryService(JwBindingMapper bindings,JwSessionStore sessions,
                              KingosoftExamClient exams,KingosoftClassroomClient classrooms) {
        this.bindings=bindings;this.sessions=sessions;this.exams=exams;this.classrooms=classrooms;
    }
    public ExamFilters examFilters(Long userId,String semesterCode) {
        return withSession(userId,ctx->examFilters(ctx,semesterCode));
    }
    private ExamFilters examFilters(Context ctx,String code) {
        return cached(ctx,"exam-filters|"+safe(code),()->{
            List<JwOption> terms=validatedTerms(exams.semesters(ctx.cookie()));
            JwOption selected=select(terms,code,"学期",false);
            List<JwOption> rounds=selected==null?List.of():exams.rounds(ctx.cookie(),selected.code());
            return new ExamFilters(selected==null?null:selected.code(),selected==null?null:selected.name(),terms,
                    rounds,SOURCE,Instant.now());
        });
    }
    public ExamReport examReport(Long userId,String code,String round) {
        return withSession(userId,ctx->{
            var filters=examFilters(ctx,code);
            JwOption selected=select(filters.availableRounds(),round,"考试轮次",false);
            return cached(ctx,"exams|"+safe(filters.semesterCode())+"|"+(selected==null?"":selected.code()),()->{
                var items=selected==null?List.<KingosoftExamClient.Exam>of():exams.exams(ctx.cookie(),
                        new JwOption(filters.semesterCode(),filters.semesterName()),selected);
                String message=filters.semesterCode()==null?"暂无已发布的考试学期":selected==null?"该学期暂无已发布的考试轮次":
                        items.isEmpty()?selected.name()+" 暂无考试课程记录":"查询成功";
                return new ExamReport(filters.semesterCode(),filters.semesterName(),selected==null?null:selected.code(),
                        selected==null?null:selected.name(),items.isEmpty(),items.size(),items,"STUDENT",message,SOURCE,Instant.now());
            });
        });
    }
    public ClassroomFilters classroomFilters(Long userId,String code,String campusId) {
        return withSession(userId,ctx->classroomFilters(ctx,code,campusId));
    }
    private ClassroomFilters classroomFilters(Context ctx,String code,String campusId) {
        return cached(ctx,"room-filters|"+safe(code)+"|"+safe(campusId),()->{
            List<JwOption> terms=validatedTerms(classrooms.semesters(ctx.cookie()));
            JwOption semester=select(terms,code,"学期",false);
            List<JwOption> campuses=classrooms.campuses(ctx.cookie());
            JwOption campus=select(campuses,campusId,"校区",false);
            var buildings=campus==null?List.<JwOption>of():classrooms.buildings(ctx.cookie(),campus.code());
            return new ClassroomFilters(semester==null?null:semester.code(),semester==null?null:semester.name(),
                    terms,campus,campuses,buildings,classrooms.types(ctx.cookie()),ALL_SECTIONS,SOURCE,Instant.now());
        });
    }
    public ClassroomReport emptyClassrooms(Long userId,String semester,String campusId,String buildingId,
                                          Integer week,Integer weekday,String sectionText,String roomType,
                                          Integer minCapacity,boolean includeNonClassrooms,Integer page,Integer pageSize) {
        int requestedPage=page==null?1:page, size=pageSize==null?20:pageSize;
        if(week==null||week<1||week>53||weekday==null||weekday<1||weekday>7
                ||requestedPage<1||requestedPage>100000||size<1||size>100
                ||(minCapacity!=null&&(minCapacity<1||minCapacity>10000))) throw invalid("周次、星期、容量或分页参数不合法");
        List<Integer> sections=parseSections(sectionText);
        return withSession(userId,ctx->{
            var filters=classroomFilters(ctx,semester,campusId);
            JwOption building=select(filters.buildings(),buildingId,"楼栋",true);
            JwOption type=select(filters.roomTypes(),roomType,"教室类型",true);
            if(filters.semesterCode()==null||filters.campus()==null) throw invalid("学校尚未发布可查询的学期或校区");
            String buildingCode=building==null?"":building.code(),typeCode=type==null?"":type.code();
            // 仅缓存原始查询结果；本地过滤/分页由同一基础数据计算，所有上游维度都进入 key。
            String key="rooms|"+filters.semesterCode()+"|"+filters.campus().code()+"|"+buildingCode+"|"+
                    typeCode+"|"+week+"|"+weekday+"|"+sections;
            RoomSnapshot snapshot=cached(ctx,key,()->new RoomSnapshot(classrooms.empty(ctx.cookie(),filters.semesterCode(),
                    filters.campus().code(),buildingCode,typeCode,week,weekday,sections),Instant.now()));
            int excluded=includeNonClassrooms?0:(int)snapshot.rooms().stream().filter(r->!r.physicalRoom()).count();
            var filtered=snapshot.rooms().stream().filter(r->includeNonClassrooms||r.physicalRoom())
                    .filter(r->minCapacity==null||r.capacity()>=minCapacity).toList();
            int from=Math.min((requestedPage-1)*size,filtered.size()),to=Math.min(from+size,filtered.size());
            return new ClassroomReport(filters.semesterCode(),filters.semesterName(),filters.campus(),building,week,
                    weekday,sections,sections.equals(ALL_SECTIONS),snapshot.rooms().size(),excluded,filtered.size(),
                    requestedPage,size,List.copyOf(filtered.subList(from,to)),SOURCE,snapshot.syncedAt());
        });
    }

    public static List<Integer> parseSections(String text) {
        if(text==null||text.isBlank()) return ALL_SECTIONS;
        if(text.length()>100) throw invalid("节次格式不合法");
        var numbers=new TreeSet<Integer>();
        for(String part:text.split(",",-1)) {
            if(!part.trim().matches("\\d{1,2}(?:-\\d{1,2})?")) throw invalid("节次格式应为 1-2,3-4 或单个小节");
            String[] ends=part.trim().split("-");int first=Integer.parseInt(ends[0]),last=ends.length==1?first:Integer.parseInt(ends[1]);
            if(first<1||last>12||first>last) throw invalid("节次应在 1 至 12 之间");
            IntStream.rangeClosed(first,last).forEach(numbers::add);
        }
        return List.copyOf(numbers);
    }
    private <T>T withSession(Long userId,java.util.function.Function<Context,T> action) {
        synchronized(locks[Math.floorMod(userId.hashCode(),locks.length)]) {
            JwBindingEntity binding=bindings.findByUserId(userId);
            if(binding==null||!"AUTHENTICATED".equals(binding.getAuthStatus())) throw new BusinessException(ErrorCode.JW_SESSION_EXPIRED);
            if(!"STUDENT".equals(binding.getIdentityKind())) throw new BusinessException(ErrorCode.FORBIDDEN,"当前查询仅支持学生教务账号");
            var session=sessions.find(userId);
            if(session.isEmpty()||(binding.getSessionExpiresAt()!=null&&binding.getSessionExpiresAt().isBefore(LocalDateTime.now()))) {
                expired(userId,binding);throw new BusinessException(ErrorCode.JW_SESSION_EXPIRED);
            }
            String fingerprint=fingerprint(binding.getId()+"|"+binding.getVersion()+"|"+session.get().cookieHeader()+"|"+session.get().homeUrl());
            try { return action.apply(new Context(userId,session.get().cookieHeader(),fingerprint)); }
            catch(BusinessException e) {
                if(ErrorCode.JW_SESSION_EXPIRED.getCode().equals(e.getCode())) expired(userId,binding);
                throw e;
            }
        }
    }
    private void expired(Long userId,JwBindingEntity binding) {
        sessions.delete(userId);
        synchronized(cache) { cache.keySet().removeIf(k->k.startsWith(userId+"|")); }
        var update=new JwBindingEntity();update.setId(binding.getId());update.setVersion(binding.getVersion());update.setAuthStatus("EXPIRED");
        bindings.updateById(update);
    }
    @SuppressWarnings("unchecked") private <T>T cached(Context ctx,String query,Supplier<T> load) {
        String key=ctx.userId()+"|"+ctx.fingerprint()+"|"+query;
        synchronized(cache) {
            var old=cache.get(key);
            if(old!=null&&old.expiresAt()>System.currentTimeMillis()) return (T)old.value();
            cache.remove(key);
        }
        T value=load.get();
        synchronized(cache) {
            long now=System.currentTimeMillis();cache.entrySet().removeIf(e->e.getValue().expiresAt()<=now);
            while(cache.size()>=CACHE_LIMIT) cache.remove(cache.keySet().iterator().next());
            cache.put(key,new Cached(value,now+TTL));
        }
        return value;
    }
    private static List<JwOption> validatedTerms(List<JwOption> terms) {
        if(terms.stream().anyMatch(t->!t.code().matches("\\d{4}[01]"))) throw JwQueryTransport.upstream();
        return terms;
    }
    private static JwOption select(List<JwOption> options,String code,String label,boolean optional) {
        if(code==null||code.isBlank()) return optional||options.isEmpty()?null:options.get(0);
        return options.stream().filter(o->o.code().equals(code.trim())).findFirst().orElseThrow(()->invalid(label+"不在学校已发布的选项中"));
    }
    private static String safe(String s) {
        if(s!=null&&(s.length()>32||s.contains("|")||!s.matches("[A-Za-z0-9, -]*"))) throw invalid("筛选参数不合法");
        return s==null?"":s.trim();
    }
    private static String fingerprint(String s) {
        try { return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(s.getBytes(StandardCharsets.UTF_8))); }
        catch(Exception e) { throw new IllegalStateException(e); }
    }
    private static BusinessException invalid(String s) { return new BusinessException(ErrorCode.INVALID_PARAMETER,s); }
    private record Context(Long userId,String cookie,String fingerprint) { }
    private record Cached(Object value,long expiresAt) { }
    private record RoomSnapshot(List<KingosoftClassroomClient.Room> rooms,Instant syncedAt) { }
}
