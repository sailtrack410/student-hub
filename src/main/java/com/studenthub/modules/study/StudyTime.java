package com.studenthub.modules.study;

import java.time.*;
import java.util.regex.Pattern;

final class StudyTime {
    static final ZoneId ZONE = ZoneId.of("Asia/Shanghai");
    private static final Pattern DATE = Pattern.compile("^(\\d{4})[-/.年](\\d{1,2})[-/.月](\\d{1,2})(?:日)?(?:\\s*[（(](?:星期|周)[一二三四五六日天][）)])?$");
    private static final Pattern RANGE = Pattern.compile("^(\\d{1,2})[:：](\\d{2})\\s*[-—–~～至]\\s*(\\d{1,2})[:：](\\d{2})$");
    record Interval(Instant start, Instant end) {}
    static Interval parse(String date, String time) {
        if (date == null || time == null) return new Interval(null, null);
        var d = DATE.matcher(date.trim()); var t = RANGE.matcher(time.trim());
        if (!d.matches() || !t.matches()) return new Interval(null, null);
        try {
            LocalDate day = LocalDate.of(Integer.parseInt(d.group(1)), Integer.parseInt(d.group(2)), Integer.parseInt(d.group(3)));
            LocalTime start = LocalTime.of(Integer.parseInt(t.group(1)), Integer.parseInt(t.group(2)));
            LocalTime end = LocalTime.of(Integer.parseInt(t.group(3)), Integer.parseInt(t.group(4)));
            if (!end.isAfter(start)) return new Interval(null, null);
            return new Interval(at(day, start), at(day, end));
        } catch (DateTimeException ex) { return new Interval(null, null); }
    }
    static Instant at(LocalDate date, LocalTime time) { return date.atTime(time).atZone(ZONE).toInstant(); }
    static String status(Instant start, Instant end, Instant now) {
        if (start == null || end == null) return "UNKNOWN";
        if (now.isBefore(start)) return "UPCOMING";
        return now.isBefore(end) ? "IN_PROGRESS" : "ENDED";
    }
}
