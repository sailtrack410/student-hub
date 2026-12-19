package com.studenthub.modules.home;

import com.studenthub.modules.home.service.HomeDashboardService;
import com.studenthub.modules.identity.security.AuthenticatedUser;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;

import static org.junit.jupiter.api.Assertions.*;

@SpringBootTest
@ActiveProfiles("test")
@Transactional
class HomePriorityIntegrationTest {
    @Autowired HomeDashboardService home;
    @Autowired JdbcTemplate jdbc;

    private final AuthenticatedUser student = new AuthenticatedUser(1002L, 1L, 10L, "requester", "测试",
            "STUDENT", "APPROVED", List.of(), List.of(), null, null);

    @Test
    void olderConfirmationBeatsNewerLeave() {
        prepareRequests();
        var selected = home.dashboard(student).inProgressRequest();
        assertEquals(3002L, selected.requestId());
        assertEquals("待验收", selected.statusLabel());
        assertTrue(selected.availableActions().contains("CONFIRM"));
        assertEquals("PENDING_CONFIRMATION", selected.businessStatus());
    }

    @Test
    void nearestDeadlineWinsWhenNeitherRequiresConfirmation() {
        prepareRequests();
        jdbc.update("UPDATE work_order SET status='PROCESSING', due_at='2026-12-01 12:00:00' WHERE id=4001");
        assertEquals(3002L, home.dashboard(student).inProgressRequest().requestId());
    }

    @Test
    void archivedOrderCannotDisplaceLeave() {
        prepareRequests();
        jdbc.update("UPDATE work_order SET flow_archived=TRUE WHERE id=4001");
        var selected = home.dashboard(student).inProgressRequest();
        assertEquals(3001L, selected.requestId());
        assertEquals("已批准，待销假", selected.statusLabel());
        assertTrue(selected.availableActions().isEmpty());
    }

    private void preparePickup() {
        prepareRequests();
        jdbc.update("""
                UPDATE service_request SET flow_type='MANUAL', item_code='CERT-ENROLL', leave_end_at=NULL,
                       pickup_location='教务处', pickup_time='上午' WHERE id=3001
                """);
    }

    @Test
    void confirmationBeatsPickup() {
        preparePickup();
        assertEquals(3002L, home.dashboard(student).inProgressRequest().requestId());
    }

    @Test
    void pickupBeatsOrdinaryProcessing() {
        preparePickup();
        jdbc.update("UPDATE work_order SET status='PROCESSING',due_at='2026-12-01 12:00:00' WHERE id=4001");
        var selected = home.dashboard(student).inProgressRequest();
        assertEquals(3001L, selected.requestId());
        assertEquals("READY_FOR_PICKUP", selected.businessStatus());
        assertEquals("待领取", selected.statusLabel());
    }

    @Test
    void pickedUpCertificateLeavesHomeQueue() {
        preparePickup();
        jdbc.update("UPDATE service_request SET status='COMPLETED', picked_up_at=CURRENT_TIMESTAMP WHERE id=3001");
        jdbc.update("UPDATE work_order SET status='PROCESSING' WHERE id=4001");
        assertEquals(3002L, home.dashboard(student).inProgressRequest().requestId());
    }

    private void prepareRequests() {
        jdbc.update("UPDATE service_request SET deleted=1 WHERE requester_id=1002 AND id NOT IN (3001,3002)");
        jdbc.update("""
                UPDATE service_request SET flow_type='LEAVE_APPROVAL', status='PROCESSING', item_name='请假',
                  submitted_at='2026-12-01 10:00:00', leave_end_at='2026-12-02 10:00:00' WHERE id=3001
                """);
        jdbc.update("UPDATE service_request SET submitted_at='2026-11-30 10:00:00' WHERE id=3002");
        jdbc.update("UPDATE work_order SET status='PENDING_CONFIRMATION', due_at='2026-12-03 10:00:00' WHERE id=4001");
    }
}
