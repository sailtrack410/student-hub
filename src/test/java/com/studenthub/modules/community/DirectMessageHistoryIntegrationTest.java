package com.studenthub.modules.community;

import com.studenthub.modules.community.entity.CommunityDirectMessageEntity;
import com.studenthub.modules.community.mapper.CommunityDirectMessageMapper;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDateTime;
import java.util.List;
import java.util.stream.LongStream;

import static org.junit.jupiter.api.Assertions.assertEquals;

@SpringBootTest
@ActiveProfiles("test")
@Transactional
class DirectMessageHistoryIntegrationTest {
    private static final LocalDateTime START = LocalDateTime.of(2026, 12, 1, 10, 0);

    @Autowired
    private JdbcTemplate jdbc;
    @Autowired
    private CommunityDirectMessageMapper messages;

    @Test
    void returnsLatest200InChronologicalOrderWithinTheConversation() {
        for (int i = 1; i <= 240; i++) {
            boolean outgoing = i % 2 == 0;
            // 第 40、41 条同秒，截断时应保留 ID 较大的一条。
            insert(900000L + i, 1, outgoing ? 101 : 202, outgoing ? 202 : 101, i / 2, false);
        }
        insert(900241, 2, 202, 101, 121, false);
        insert(900242, 1, 101, 303, 122, false);
        insert(900243, 1, 202, 101, 123, true);

        assertEquals(LongStream.rangeClosed(900041, 900240).boxed().toList(), conversationIds());
    }

    @Test
    void ordersByTimeBeforeUsingIdToBreakTies() {
        insert(900003, 1, 101, 202, 1, false);
        insert(900002, 1, 202, 101, 2, false);
        insert(900001, 1, 101, 202, 2, false);

        assertEquals(List.of(900003L, 900001L, 900002L), conversationIds());
    }

    private List<Long> conversationIds() {
        return messages.conversation(1L, 101L, 202L).stream()
                .map(CommunityDirectMessageEntity::getId).toList();
    }

    private void insert(long id, long campus, long sender, long receiver, int seconds, boolean deleted) {
        LocalDateTime time = START.plusSeconds(seconds);
        jdbc.update("""
                INSERT INTO community_direct_message
                    (id, campus_id, sender_id, receiver_id, content, created_at, updated_at,
                     created_by, updated_by, deleted)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """, id, campus, sender, receiver, "message-" + id, time, time, sender, sender, deleted ? 1 : 0);
    }
}
