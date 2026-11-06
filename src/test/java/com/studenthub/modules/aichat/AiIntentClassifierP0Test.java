package com.studenthub.modules.aichat;
import com.studenthub.modules.aichat.intent.*;
import org.junit.jupiter.api.Test;
import java.time.*;
import static org.junit.jupiter.api.Assertions.*;
class AiIntentClassifierP0Test {
 final AiIntentClassifier c=new AiIntentClassifier(Clock.fixed(Instant.parse("2026-12-31T02:00:00Z"),ZoneId.of("Asia/Shanghai")));
 @Test void unfinishedMustNeverMatchCompleted() {
  for(String text:new String[]{"我的申请未完成","未完成的工单","还没完成的申请进度","未完成的申请","我的申请尚未完成","我的工单未办结","我的申请还没有完成","我的工单未办完"}) {
   assertEquals(AiIntent.MY_REQUESTS,c.classify(text).intent(),text);assertEquals("IN_PROGRESS",c.classify(text).statusFilter(),text);
  }
  assertEquals("COMPLETED",c.classify("我的已完成工单").statusFilter());
 }
 @Test void weekAndWeekdayKeepOffsetAcrossYearBoundary() {
  assertEquals(LocalDate.of(2027,1,4),c.classify("下周一有什么课").date());
  assertEquals(AiIntent.SCHEDULE_WEEK,c.classify("下周课表").intent());
  assertEquals(LocalDate.of(2027,1,4),c.classify("下周课表").date());
  assertEquals(LocalDate.of(2026,12,28),c.classify("本周周一的课").date());
  assertEquals(AiIntent.SCHEDULE_DAY,c.classify("本周周一的课").intent());
  assertEquals(LocalDate.of(2026,12,23),c.classify("上周三的课程").date());
  assertEquals(LocalDate.of(2027,1,11),c.classify("下下周课程").date());
 }
 @Test void flowPresetAndUnqualifiedWeekStillWork() {
  assertEquals(AiIntent.SERVICE_ACTION,c.classify("宿舍报修流转").intent());
  assertEquals(LocalDate.of(2026,12,28),c.classify("这周课表").date());
 }
}
