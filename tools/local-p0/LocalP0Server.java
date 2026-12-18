package localp0;

import com.studenthub.StudentHubApplication;
import com.studenthub.modules.aichat.service.AiConfigService;
import com.studenthub.modules.notification.service.NotificationService;
import com.studenthub.modules.notification.service.dto.NotificationSendCommand;
import com.studenthub.modules.schedule.entity.ScheduleCourseEntity;
import com.studenthub.modules.schedule.entity.ScheduleSemesterEntity;
import com.studenthub.modules.schedule.mapper.ScheduleCourseMapper;
import com.studenthub.modules.schedule.mapper.ScheduleSemesterMapper;
import org.springframework.boot.SpringApplication;
import org.springframework.jdbc.core.JdbcTemplate;

import java.nio.file.*;
import java.sql.*;
import java.time.*;
import java.time.temporal.TemporalAdjusters;
import java.util.*;

/** Local acceptance launcher: ordinary application beans, isolated persistent data, real AI provider. */
public class LocalP0Server {
    public static void main(String[] args) throws Exception {
        var context = SpringApplication.run(StudentHubApplication.class, args);
        var jdbc = context.getBean(JdbcTemplate.class);
        jdbc.execute("CREATE TABLE IF NOT EXISTS local_p0_seed(id INT PRIMARY KEY)");
        if (jdbc.queryForObject("SELECT COUNT(*) FROM local_p0_seed", Integer.class) == 0) {
            // Only the four AI configuration tables are read from the configured development DB.
            // Business records and sessions stay in the local H2 database.
            Properties properties = new Properties();
            try (var reader = Files.newBufferedReader(Path.of(".env"))) { properties.load(reader); }
            try (var source = DriverManager.getConnection(properties.getProperty("DB_URL"),
                    properties.getProperty("DB_USERNAME"), properties.getProperty("DB_PASSWORD"))) {
                source.setReadOnly(true);
                for (String table : List.of("ai_default_model", "ai_model", "ai_provider", "ai_config")) {
                    jdbc.update("DELETE FROM " + table);
                }
                for (String table : List.of("ai_provider", "ai_model", "ai_default_model", "ai_config")) {
                    try (var statement = source.createStatement(); var rows = statement.executeQuery("SELECT * FROM " + table)) {
                        var metadata = rows.getMetaData();
                        var columns = new ArrayList<String>();
                        for (int i = 1; i <= metadata.getColumnCount(); i++) columns.add(metadata.getColumnName(i));
                        String sql = "INSERT INTO " + table + "(" + String.join(",", columns) + ") VALUES ("
                                + String.join(",", Collections.nCopies(columns.size(), "?")) + ")";
                        while (rows.next()) {
                            Object[] values = new Object[columns.size()];
                            for (int i = 0; i < values.length; i++) values[i] = rows.getObject(i + 1);
                            jdbc.update(sql, values);
                        }
                    }
                }
            }
            jdbc.update("UPDATE ai_config SET hourly_message_limit=200 WHERE id=1");
            var semesters = context.getBean(ScheduleSemesterMapper.class);
            var courses = context.getBean(ScheduleCourseMapper.class);
            var monday = LocalDate.now().with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY));
            var semester = new ScheduleSemesterEntity();
            semester.setUserId(1002L); semester.setSemesterCode("LOCAL-P0");
            semester.setSemesterName("本地验收学期"); semester.setFirstMonday(monday); semester.setTotalWeeks(16);
            semesters.insert(semester);
            for (int week = 1; week <= 2; week++) for (int day : new int[]{1, 3}) {
                var course = new ScheduleCourseEntity();
                course.setUserId(1002L); course.setSemesterCode("LOCAL-P0"); course.setSemesterName("本地验收学期");
                course.setCourseName((week == 1 ? "本周" : "下周") + (day == 1 ? "高等数学" : "大学英语"));
                course.setDayOfWeek(day); course.setStartSection(1); course.setEndSection(2);
                course.setWeeks("" + week); course.setWeekParity(0); course.setTimeRange("08:20-09:50");
                courses.insert(course);
            }
            jdbc.update("DELETE FROM notification WHERE recipient_id IN (1002,1003)");
            var notices = context.getBean(NotificationService.class);
            notices.send(new NotificationSendCommand(1002L,"REQUEST","申请已受理","宿舍空调不制冷","SERVICE_REQUEST",3001L));
            notices.send(new NotificationSendCommand(1002L,"WORK_ORDER","工单处理中","宿舍水龙头漏水","WORK_ORDER",4001L));
            Long section = jdbc.queryForObject("SELECT MIN(id) FROM community_section WHERE campus_id=1 AND deleted=0", Long.class);
            jdbc.update("INSERT INTO community_post(id,campus_id,section_id,author_id,title,content,created_at,updated_at,created_by,updated_by) VALUES(900001,1,?,1003,'本地P0通知验收帖子','点击通知打开本帖',CURRENT_TIMESTAMP,CURRENT_TIMESTAMP,1003,1003)", section);
            notices.send(new NotificationSendCommand(1002L,"COMMUNITY_COMMENT","收到评论","查看帖子评论","COMMUNITY_POST",900001L));
            notices.send(new NotificationSendCommand(1003L,"WORK_ORDER","工单已指派","宿舍水龙头漏水","WORK_ORDER",4001L));
            for (int i = 0; i < 3; i++) jdbc.update("INSERT INTO community_direct_message(id,campus_id,sender_id,receiver_id,content,created_at,updated_at,created_by,updated_by) VALUES(?,1,1003,1002,?,CURRENT_TIMESTAMP,CURRENT_TIMESTAMP,0,0)",908100L+i,"本地验收私信"+i);
            jdbc.update("INSERT INTO local_p0_seed(id) VALUES(1)");
        }
        jdbc.update("UPDATE sys_config SET config_value='true' WHERE config_key='feature.ai' AND campus_id=0");
        context.getBean(AiConfigService.class).refreshRuntime();
        var snapshot = com.studenthub.integration.ai.AiRuntimeConfig.current();
        if (snapshot == null || !snapshot.enabled() || snapshot.chat() == null) throw new IllegalStateException("Real chat configuration missing");
        System.out.println("LOCAL P0 READY; real AI model=" + snapshot.chat().model() + "; no AI bean replacement");
    }
}
