package com.studenthub.integration.jw.query;

import com.studenthub.exception.BusinessException;
import org.junit.jupiter.api.Test;
import java.nio.file.*;
import static org.junit.jupiter.api.Assertions.*;

class KingosoftQueryParserTest {
    final KingosoftExamClient exams=new KingosoftExamClient(null);
    final KingosoftClassroomClient rooms=new KingosoftClassroomClient(null);
    static String fixture(String name) throws Exception { return Files.readString(Path.of("src/test/resources/jwquery/"+name)); }
    @Test void realSchoolExamEmptyPage() throws Exception { assertEquals(0,exams.parse(fixture("exams-empty-school.html")).size()); }
    @Test void realSchoolThreePageClassroomReportPreservesAllRowsAndFiltersPlaces() throws Exception {
        var r=rooms.parse(fixture("classrooms-school.html"));assertEquals(121,r.size());
        assertEquals(121,r.stream().map(KingosoftClassroomClient.Room::roomName).distinct().count());
        assertEquals(16,r.stream().filter(x->!x.physicalRoom()).count());
        assertTrue(r.stream().anyMatch(x->x.roomName().contains("学习通平台")&&!x.physicalRoom()));
        assertTrue(r.stream().anyMatch(x->x.capacity()>100&&x.physicalRoom()));
        assertTrue(r.stream().anyMatch(x->x.roomName().contains("众立-504")));
    }
    @Test void syntheticNonemptyExamMapsByHeaderRatherThanColumnOrder() {
        var r=exams.parse("<h1>考试安排表</h1><table><tr><th>座位号</th><th>课程名称</th><th>考试地点</th><th>考试日期</th><th>考试时间</th><th>考核方式</th></tr>"
                +"<tr><td>27</td><td>[C001] 测试课程</td><td>待定教室</td><td>2026-11-12</td><td>14:00-16:00</td><td>考试</td></tr></table>");
        assertEquals(1,r.size());assertEquals("C001",r.get(0).courseCode());assertEquals("测试课程",r.get(0).courseName());
        assertEquals("待定教室",r.get(0).location());assertEquals("27",r.get(0).seatNo());assertEquals("2026-11-12",r.get(0).examDate());
    }
    @Test void changedExamMarkupAndErrorPagesAreNotEmptyResults() {
        for(String s:new String[]{"<html>系统维护</html>","<h1>考试安排表</h1><table><tr><td>新结构</td></tr></table>"})
            assertThrows(BusinessException.class,()->exams.parse(s));
    }
    @Test void classroomCountMismatchAndPartialPagesFailClosed() throws Exception {
        String s=fixture("classrooms-school.html");assertThrows(BusinessException.class,()->rooms.parse(s.replace("空闲教室数：53","空闲教室数：54")));
        assertThrows(BusinessException.class,()->rooms.parse("<h1>空闲教室一览表</h1><table><tr><td>新结构</td></tr></table>"));
    }
    @Test void explicitClassroomEmptyMarkerIsAccepted() {
        assertTrue(rooms.parse("<h1>空闲教室一览表</h1><div>没有检索到记录!</div>").isEmpty());
    }
}
