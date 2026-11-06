package com.studenthub.modules.pdm.service;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.NullNode;
import com.studenthub.integration.pdm.PdmClient;
import com.studenthub.integration.pdm.PdmLinkParser;
import com.studenthub.modules.pdm.PdmException;
import com.studenthub.modules.pdm.config.PdmProperties;
import com.studenthub.modules.pdm.controller.dto.PdmResponses.*;
import com.studenthub.modules.pdm.repository.PdmRepository;
import com.studenthub.modules.systemconfig.security.ConfigSecretCipher;
import org.springframework.stereotype.Service;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.time.*;
import java.util.*;
import java.util.function.Supplier;
import java.util.stream.IntStream;

@Service
public class PdmService {
    private final PdmRepository repository;
    private final PdmClient client;
    private final PdmLinkParser parser;
    private final ConfigSecretCipher cipher;
    private final ObjectMapper json;
    private final PdmProperties properties;
    private final Object[] locks = IntStream.range(0, 64).mapToObj(i -> new Object()).toArray();
    private final Map<String, Snapshot> cache = new LinkedHashMap<>(16, .75f, true);
    private record MentorResult(Mentor mentor, MentorStatus status) { }
    private record ReviewsResult(JsonNode items, MentorReviewsStatus status) { }
    private record Snapshot(Instant at, Profile profile, MentorResult mentor, JsonNode tasks, JsonNode credits) { }
    public PdmService(PdmRepository repository, PdmClient client, PdmLinkParser parser,
                      ConfigSecretCipher cipher, ObjectMapper json, PdmProperties properties) {
        this.repository = repository; this.client = client; this.parser = parser;
        this.cipher = cipher; this.json = json; this.properties = properties;
    }
    private Object lock(Long id) { return locks[Math.floorMod(id.hashCode(), locks.length)]; }
    public Connection importLink(Long userId, ImportRequest request) {
        synchronized (lock(userId)) {
            String token = parser.token(request.url());
            if (!cipher.available()) throw PdmException.configuration();
            // Do not trust the decoded JWT identity and do not change the platform identity.
            Profile profile = profile(data(client.get(token, "/user/getBaseInfo", Map.of())));
            var old = repository.find(userId).orElse(null);
            if (old != null && !old.pdmUserId().equals(profile.pdmUserId()) && !request.replace()) throw PdmException.conflict();
            Instant now = Instant.now();
            String revision = UUID.randomUUID().toString();
            var next = new PdmRepository.Connection(userId, profile.pdmUserId(), revision,
                    cipher.encrypt(key(userId, revision), token), stringify(profile), "CONNECTED", now, now, null);
            repository.save(next, old);
            invalidate(userId);
            return view(next);
        }
    }
    public Connection connection(Long userId) {
        synchronized (lock(userId)) { return repository.find(userId).map(this::view).orElseGet(() -> new Connection("DISCONNECTED", "PDM", null, false, null, null, null, null)); }
    }
    public void disconnect(Long userId) {
        synchronized (lock(userId)) { repository.disconnect(userId); invalidate(userId); }
    }
    public Data<Overview> overview(Long userId, boolean refresh) {
        return run(userId, () -> {
            var c = connected(userId); var s = snapshot(c, refresh);
            return new Data<>("PDM", s.at(), new Overview(connection(userId), s.mentor().mentor(), tasks(s.tasks()), notices(c, s.tasks()), s.credits().deepCopy(), s.mentor().status()));
        });
    }
    public Data<Tasks> todos(Long userId, boolean refresh) {
        return run(userId, () -> { var s = snapshot(connected(userId), refresh); return new Data<>("PDM", s.at(), tasks(s.tasks())); });
    }
    public Data<Notices> notifications(Long userId, boolean refresh) {
        return run(userId, () -> { var c = connected(userId); var s = snapshot(c, refresh); return new Data<>("PDM", s.at(), notices(c, s.tasks())); });
    }
    public Notice notice(Long userId, String id) {
        if (id == null || !id.matches("[a-f0-9]{64}")) throw PdmException.invalid();
        return run(userId, () -> {
            var c = connected(userId); var s = snapshot(c, false);
            return notices(c, s.tasks()).items().stream().filter(n -> n.id().equals(id)).findFirst().orElseThrow(PdmException::notFound);
        });
    }
    public void markRead(Long userId, String id) {
        synchronized (lock(userId)) { notice(userId, id); repository.markRead(connected(userId), id); }
    }
    public Data<Records> records(Long userId, String period, Integer page, Integer pageSize, String start, String end) {
        String type = periodType(period); int p = page == null ? 1 : page, size = pageSize == null ? 20 : pageSize;
        if (p < 1 || p > 10000 || size < 1 || size > 100) throw PdmException.invalid();
        date(start); date(end);
        if (start != null && end != null && start.compareTo(end) > 0) throw PdmException.invalid();
        return run(userId, () -> {
            var c = connected(userId); var profile = storedProfile(c);
            var args = new LinkedHashMap<String,String>();
            args.put("recordType", type); args.put("accountNo", profile.pdmUserId()); args.put("pageNum", String.valueOf(p)); args.put("pageSize", String.valueOf(size));
            if (start != null) args.put("startDate", start);
            if (end != null) args.put("endDate", end);
            JsonNode body = client.get(token(c), "/note/list", args);
            if (!body.path("rows").isArray() || !body.path("total").canConvertToLong() || body.path("total").asLong() < 0) throw PdmException.unavailable();
            List<JsonNode> items = new ArrayList<>();
            for (JsonNode item : body.path("rows")) {
                String id = text(item, "id"), startDate = text(item, "startDate");
                if (id == null || id.length() > 128 || startDate == null) throw PdmException.unavailable();
                repository.rememberRecord(c, id, period, startDate);
                items.add(clean(item));
            }
            return new Data<>("PDM", Instant.now(), new Records(period, p, size, body.path("total").asLong(), List.copyOf(items)));
        });
    }
    public Data<JsonNode> record(Long userId, String id, String period, String kind) {
        periodType(period);
        if (id == null || id.length() > 128 || !("PLAN".equals(kind) || "SUMMARY".equals(kind))) throw PdmException.invalid();
        return run(userId, () -> {
            var c = connected(userId);
            String start = repository.recordDate(c, id, period).orElseThrow(PdmException::notFound);
            String token = token(c);
            JsonNode detail = data(client.get(token, kind.equals("PLAN") ? "/note/queryPlanByDiaryId" : "/note/detail",
                    kind.equals("PLAN") ? Map.of("id", id, "recordType", "", "type", "1") : Map.of("id", id, "menuType", "6", "type", "2")));
            if (detail.isNull()) throw PdmException.notFound();
            if (!detail.isObject() || !id.equals(text(detail, "id")) || !start.equals(text(detail, "startDate"))) throw PdmException.unavailable();
            ReviewsResult reviews;
            if (period.equals("DAY")) reviews = new ReviewsResult(json.createArrayNode(), MentorReviewsStatus.NOT_SUPPORTED);
            else {
                String reviewType = kind.equals("PLAN") ? periodType(period) : period.equals("WEEK") ? "5" : "6";
                String month = period.equals("WEEK") ? start : start.substring(0, 7);
                // Historical feedback remains readable even if no mentor is currently bound.
                reviews = mentorReviews(token, Map.of("accountNo", storedProfile(c).studentNo(), "summaryMonth", month, "recordType", reviewType));
            }
            var result = json.createObjectNode(); result.put("period", period); result.put("kind", kind);
            result.set("detail", clean(detail)); result.set("mentorReviews", clean(reviews.items()));
            result.put("mentorReviewsStatus", reviews.status().name());
            return new Data<>("PDM", Instant.now(), result);
        });
    }
    public Data<JsonNode> termOptions(Long userId) {
        return run(userId, () -> new Data<>("PDM", Instant.now(), clean(data(client.get(token(connected(userId)), "/term/goal/academicYearAndTerm", Map.of())))));
    }
    public Data<JsonNode> termGoal(Long userId, String year, String term) {
        if (year != null && (year.isBlank() || year.length() > 32) || term != null && (term.isBlank() || term.length() > 32)) throw PdmException.invalid();
        return run(userId, () -> {
            var c = connected(userId); var profile = storedProfile(c);
            String selectedYear = year == null ? profile.academicYear() : year, selectedTerm = term == null ? profile.term() : term;
            if (selectedYear == null || selectedTerm == null) throw PdmException.invalid();
            return new Data<>("PDM", Instant.now(), clean(data(client.get(token(c), "/term/goal/detail", Map.of("academicYear", selectedYear, "termType", selectedTerm)))));
        });
    }
    public Data<Achievements> achievements(Long userId) {
        return run(userId, () -> {
            var c = connected(userId); String token = token(c); var p = storedProfile(c);
            JsonNode credits = fetch(token, "/my/achievement", Map.of());
            JsonNode abilities = fetch(token, "/achievement/student/abilityStatistics", Map.of());
            JsonNode statistics = fetch(token, "/achievement/student/statistics", Map.of());
            JsonNode assessment = fetch(token, "/assessment/score/detail", Map.of());
            JsonNode graduation = fetch(token, "/common/myGraduation", Map.of("studentNo", p.studentNo()));
            JsonNode employment = fetch(token, "/common/myJob", Map.of("studentNo", p.studentNo()));
            JsonNode cap = fetch(token, "/my/cap/courses", Map.of("studentNo", p.studentNo(), "academicYear", optional(p.academicYear()), "term", optional(p.term())));
            return new Data<>("PDM", Instant.now(), new Achievements(credits, abilities, statistics, assessment, graduation, employment, cap));
        });
    }
    private JsonNode fetch(String token, String path, Map<String,String> args) { return clean(data(client.get(token, path, args))); }
    private MentorResult mentor(String token) {
        try {
            JsonNode tutor = data(client.get(token, "/user/getTutorInfo", Map.of()));
            if (tutor.isNull()) return new MentorResult(null, MentorStatus.UNBOUND);
            if (!tutor.isObject()) throw PdmException.unavailable();
            for (String field : List.of("tutorNo", "tutorName", "avatar")) {
                if (tutor.hasNonNull(field) && !tutor.get(field).isTextual()) throw PdmException.unavailable();
            }
            String number = nonBlank(text(tutor, "tutorNo")), name = nonBlank(text(tutor, "tutorName")), avatar = nonBlank(text(tutor, "avatar"));
            if (number == null && name == null && avatar == null) return new MentorResult(null, MentorStatus.UNBOUND);
            if (number == null || name == null) throw PdmException.unavailable();
            return new MentorResult(new Mentor(number, name, safeAvatar(avatar)), MentorStatus.BOUND);
        } catch (PdmException e) {
            // Only optional-module availability failures degrade. Expiry must purge credentials in run().
            if (!e.code().equals("PDM_502_01")) throw e;
            return new MentorResult(null, MentorStatus.UNAVAILABLE);
        }
    }
    private ReviewsResult mentorReviews(String token, Map<String,String> args) {
        try {
            JsonNode items = data(client.get(token, "/note/tutor/reviewList", args));
            if (items.isNull()) items = json.createArrayNode();
            if (!items.isArray()) throw PdmException.unavailable();
            for (JsonNode item : items) if (!item.isObject()) throw PdmException.unavailable();
            return new ReviewsResult(items, items.isEmpty() ? MentorReviewsStatus.EMPTY : MentorReviewsStatus.AVAILABLE);
        } catch (PdmException e) {
            if (!e.code().equals("PDM_502_01")) throw e;
            return new ReviewsResult(json.createArrayNode(), MentorReviewsStatus.UNAVAILABLE);
        }
    }
    private static String nonBlank(String value) { return value == null || value.isBlank() ? null : value.strip(); }
    private Snapshot snapshot(PdmRepository.Connection c, boolean refresh) {
        String key = c.userId() + "|" + c.revision();
        if (!refresh && c.status().equals("CONNECTED")) synchronized (cache) {
            Snapshot old = cache.get(key);
            if (old != null && old.at().plusSeconds(Math.max(0, Math.min(300, properties.getCacheSeconds()))).isAfter(Instant.now())) return old;
        }
        String token = token(c);
        Profile p = profile(data(client.get(token, "/user/getBaseInfo", Map.of())));
        if (!p.pdmUserId().equals(c.pdmUserId())) throw PdmException.unavailable();
        MentorResult mentor = mentor(token);
        JsonNode tasks = data(client.get(token, "/my/todoList", Map.of()));
        if (!tasks.isObject() || !tasks.path("todoList").isArray() || !tasks.path("noticeList").isArray()) throw PdmException.unavailable();
        JsonNode credits = data(client.get(token, "/my/achievement", Map.of()));
        Instant now = Instant.now(); var next = new Snapshot(now, p, mentor, tasks, clean(credits));
        repository.synced(c, now);
        synchronized (cache) { cache.put(key, next); while (cache.size() > 500) cache.remove(cache.keySet().iterator().next()); }
        return next;
    }
    private Tasks tasks(JsonNode data) {
        var items = new LinkedHashMap<String,Task>();
        for (var item : data.path("todoList")) {
            String id = itemId(item); boolean completed = "1".equals(text(item, "completedFlag"));
            items.putIfAbsent(id, new Task(id, text(item, "id"), title(item, true), text(item, "todoDesc"), text(item, "todoType"),
                    text(item, "todoBusinesId"), completed ? "COMPLETED" : "PENDING", text(item, "priority"), text(item, "dueDate"), text(item, "createTime"), action(item, false)));
        }
        int completed = (int) items.values().stream().filter(t -> t.status().equals("COMPLETED")).count();
        return new Tasks(items.size() - completed, completed, List.copyOf(items.values()));
    }
    private Notices notices(PdmRepository.Connection c, JsonNode data) {
        var reads = repository.readIds(c); var items = new LinkedHashMap<String,Notice>();
        for (var item : data.path("noticeList")) {
            String id = itemId(item), upstream = text(item, "readState");
            items.putIfAbsent(id, new Notice(id, text(item, "id"), title(item, false), text(item, "todoDesc"), text(item, "todoType"),
                    text(item, "todoBusinesId"), reads.contains(id) || "1".equals(upstream), upstream, text(item, "priority"), text(item, "createTime"), action(item, true)));
        }
        return new Notices((int) items.values().stream().filter(n -> !n.read()).count(), "LOCAL_WITH_UPSTREAM_STATE", List.copyOf(items.values()));
    }
    private Action action(JsonNode item, boolean notice) {
        if (notice) return new Action("PDM_NOTIFICATION", Map.of("id", itemId(item)));
        String type = optional(text(item, "todoType"));
        return switch (type) {
            case "96" -> new Action("PDM_TERM_GOAL", Map.of());
            case "93" -> new Action("PDM_RECORDS", Map.of("period", "MONTH", "kind", "PLAN"));
            case "94" -> new Action("PDM_RECORDS", Map.of("period", "MONTH", "kind", "SUMMARY"));
            case "91", "92" -> new Action("PDM_MENTOR", Map.of());
            default -> new Action("PDM_HOME", Map.of());
        };
    }
    private String title(JsonNode item, boolean task) {
        String title = text(item, task ? "todoDesc" : "todoTitle");
        if (title == null || title.isBlank()) title = text(item, task ? "todoTitle" : "todoDesc");
        return title == null ? "" : title;
    }
    private String itemId(JsonNode item) {
        String id = text(item, "id"), type = optional(text(item, "todoType")), business = text(item, "todoBusinesId");
        String identity = id != null && !id.isBlank() ? "id:" + id : business != null && !business.isBlank() ? "business:" + type + ":" + business
                : "content:" + type + ":" + optional(text(item, "todoTitle")) + ":" + optional(text(item, "todoDesc")) + ":" + optional(text(item, "dueDate"));
        try { return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(identity.getBytes(StandardCharsets.UTF_8))); }
        catch (Exception e) { throw new IllegalStateException("SHA-256 unavailable"); }
    }
    private <T> T run(Long userId, Supplier<T> action) {
        synchronized (lock(userId)) {
            try { return action.get(); }
            catch (PdmException e) {
                if (e.code().equals("PDM_401_01") || e.code().equals("PDM_502_01")) {
                    repository.find(userId).ifPresent(c -> repository.state(c, e.code().equals("PDM_401_01") ? "REAUTH_REQUIRED" : "UNAVAILABLE"));
                    invalidate(userId);
                }
                throw e;
            }
        }
    }
    private PdmRepository.Connection connected(Long userId) {
        var c = repository.find(userId).orElseThrow(PdmException::disconnected);
        if (c.status().equals("REAUTH_REQUIRED") || c.credentialCipher() == null) throw PdmException.expired();
        return c;
    }
    private String token(PdmRepository.Connection c) {
        if (!cipher.available()) throw PdmException.configuration();
        try { return cipher.decrypt(key(c.userId(), c.revision()), c.credentialCipher()); }
        catch (IllegalStateException e) { throw PdmException.expired(); }
    }
    private static String key(Long userId, String revision) { return "pdm.credential." + userId + "." + revision; }
    private Connection view(PdmRepository.Connection c) { return new Connection(c.status(), "PDM", storedProfile(c), false, c.connectedAt(), c.lastValidatedAt(), c.lastSyncedAt(), null); }
    private Profile storedProfile(PdmRepository.Connection c) {
        try { return json.readValue(c.profileJson(), Profile.class); } catch (Exception e) { throw PdmException.unavailable(); }
    }
    private Profile profile(JsonNode data) {
        if (!data.isObject() || text(data, "userId") == null || text(data, "studentNo") == null) throw PdmException.unavailable();
        String id = text(data, "userId"), studentNo = text(data, "studentNo");
        if (id.isBlank() || id.length() > 128 || studentNo.isBlank() || studentNo.length() > 128) throw PdmException.unavailable();
        return new Profile(id, studentNo, text(data, "userName"), text(data, "className"), text(data, "gradeNo"), text(data, "academicYear"), text(data, "academicYearName"), text(data, "term"), data.path("graduate").asBoolean(false));
    }
    private String stringify(Object value) { try { return json.writeValueAsString(value); } catch (Exception e) { throw PdmException.unavailable(); } }
    private void invalidate(Long userId) { synchronized (cache) { cache.keySet().removeIf(k -> k.startsWith(userId + "|")); } }
    private static JsonNode data(JsonNode body) { if (!body.has("data")) throw PdmException.unavailable(); return body.get("data"); }
    private static String text(JsonNode node, String key) { JsonNode n = node.get(key); return n == null || n.isNull() || !n.isValueNode() ? null : n.asText(); }
    private static String optional(String text) { return text == null ? "" : text; }
    private static void date(String value) { if (value != null) try { if (value.length() != 10) throw PdmException.invalid(); LocalDate.parse(value); } catch (Exception e) { throw PdmException.invalid(); } }
    private static String periodType(String period) {
        if (period == null) throw PdmException.invalid();
        return switch (period) { case "DAY" -> "1"; case "WEEK" -> "2"; case "MONTH" -> "3"; default -> throw PdmException.invalid(); };
    }
    private static String safeAvatar(String value) { return value != null && value.startsWith("https://") && !value.contains("?") ? value : null; }
    /** Preserve source business fields, stripping credentials/URL query values from nested upstream data. */
    private JsonNode clean(JsonNode node) {
        if (node == null || node.isNull()) return NullNode.instance;
        if (node.isObject()) {
            var result = json.createObjectNode();
            node.fields().forEachRemaining(e -> {
                String key = e.getKey().toLowerCase(Locale.ROOT);
                if (!key.contains("token") && !key.contains("authorization") && !key.contains("password") && !key.contains("cookie") && !key.equals("rnstr")) result.set(e.getKey(), clean(e.getValue()));
            });
            return result;
        }
        if (node.isArray()) { var array = json.createArrayNode(); node.forEach(n -> array.add(clean(n))); return array; }
        if (node.isTextual()) return json.getNodeFactory().textNode(node.asText().replaceAll("(?i)((?:authorization|userToken|access_token)=)[^&#\\s]+", "$1[REDACTED]"));
        return node.deepCopy();
    }
}
