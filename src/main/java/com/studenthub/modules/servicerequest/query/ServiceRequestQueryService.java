package com.studenthub.modules.servicerequest.query;

import com.baomidou.mybatisplus.core.conditions.query.LambdaQueryWrapper;
import com.studenthub.modules.servicerequest.entity.ServiceRequestEntity;
import com.studenthub.modules.servicerequest.mapper.ServiceRequestMapper;
import com.studenthub.modules.servicerequest.service.RequestBusinessView;
import com.studenthub.modules.workorder.entity.WorkOrderEntity;
import com.studenthub.modules.workorder.mapper.WorkOrderMapper;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;
import java.util.Map;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
@Transactional(readOnly = true)
public class ServiceRequestQueryService implements ServiceRequestQuery {
    private final ServiceRequestMapper mapper;
    private final WorkOrderMapper workOrders;

    @Override
    public List<Request> recentForUser(Long userId, StatusFilter status, int limit) {
        if (userId == null) return List.of();
        LambdaQueryWrapper<ServiceRequestEntity> query = new LambdaQueryWrapper<ServiceRequestEntity>()
                .select(ServiceRequestEntity::getId, ServiceRequestEntity::getItemName,
                        ServiceRequestEntity::getTitle, ServiceRequestEntity::getStatus,
                        ServiceRequestEntity::getRequestNo, ServiceRequestEntity::getSubmittedAt,
                        ServiceRequestEntity::getFlowType, ServiceRequestEntity::getLeaveCancelAt,
                        ServiceRequestEntity::getItemCode, ServiceRequestEntity::getPickupLocation,
                        ServiceRequestEntity::getPickupTime, ServiceRequestEntity::getPickedUpAt)
                .eq(ServiceRequestEntity::getRequesterId, userId)
                .orderByDesc(ServiceRequestEntity::getSubmittedAt)
                .orderByDesc(ServiceRequestEntity::getId)
                .last("LIMIT " + Math.max(1, Math.min(limit, 20)));
        if (status == StatusFilter.IN_PROGRESS) {
            query.in(ServiceRequestEntity::getStatus, List.of("SUBMITTED", "PROCESSING"));
        } else if (status == StatusFilter.COMPLETED) {
            query.eq(ServiceRequestEntity::getStatus, "COMPLETED");
        }
        List<ServiceRequestEntity> rows = mapper.selectList(query);
        List<Long> repairs = rows.stream().filter(RequestBusinessView::repair).map(ServiceRequestEntity::getId).toList();
        Map<Long, String> statuses = repairs.isEmpty() ? Map.of() : workOrders.selectList(
                new LambdaQueryWrapper<WorkOrderEntity>()
                        .select(WorkOrderEntity::getRequestId, WorkOrderEntity::getStatus)
                        .in(WorkOrderEntity::getRequestId, repairs)
                        .eq(WorkOrderEntity::getFlowArchived, false))
                .stream().collect(Collectors.toMap(WorkOrderEntity::getRequestId, WorkOrderEntity::getStatus));
        return rows.stream()
                .map(r -> new Request(r.getId(), r.getItemName(), r.getTitle(), r.getStatus(),
                        r.getRequestNo(), r.getSubmittedAt(), RequestBusinessView.label(r, statuses.get(r.getId()))))
                .toList();
    }
}
