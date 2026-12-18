package com.studenthub.modules.study;
import org.junit.jupiter.api.Test;
import java.time.Instant;
import static org.junit.jupiter.api.Assertions.*;
class StudyTimeTest {
 @Test void standardAndChineseDatesUseShanghaiZone() {
  for(String date:new String[]{"2026-11-12","2026/11/12","2026年11月12日","2026-11-12（星期四）"}) {
   var t=StudyTime.parse(date,"14:00—16:00");assertEquals(Instant.parse("2026-11-12T06:00:00Z"),t.start());assertEquals(Instant.parse("2026-11-12T08:00:00Z"),t.end());
  }
 }
 @Test void uncertainOrInvalidTimesRemainUnknown() {
  for(String time:new String[]{"待定","14:00","25:00-26:00","16:00-14:00","14:00-14:00","晚上","14:00-16:00 另行通知"})assertNull(StudyTime.parse("2026-11-12",time).start());
  assertNull(StudyTime.parse("2026-02-30","14:00-16:00").start());assertNull(StudyTime.parse(null,null).end());
 }
 @Test void exactBoundariesDoNotReviewBeforeEnd() {
  var t=StudyTime.parse("2026-11-12","14:00-16:00");
  assertEquals("UPCOMING",StudyTime.status(t.start(),t.end(),t.start().minusSeconds(1)));
  assertEquals("IN_PROGRESS",StudyTime.status(t.start(),t.end(),t.start()));
  assertEquals("IN_PROGRESS",StudyTime.status(t.start(),t.end(),t.end().minusSeconds(1)));
  assertEquals("ENDED",StudyTime.status(t.start(),t.end(),t.end()));
  assertEquals("UNKNOWN",StudyTime.status(null,null,t.end()));
 }
}
