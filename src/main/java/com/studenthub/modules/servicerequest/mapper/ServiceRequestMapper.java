package com.studenthub.modules.servicerequest.mapper;

import com.baomidou.mybatisplus.core.mapper.BaseMapper;
import com.studenthub.modules.servicerequest.entity.ServiceRequestEntity;
import org.apache.ibatis.annotations.Mapper;
import org.apache.ibatis.annotations.Param;
import org.apache.ibatis.annotations.Select;

import java.util.List;

@Mapper
public interface ServiceRequestMapper extends BaseMapper<ServiceRequestEntity> {
    @Select("SELECT * FROM service_request WHERE id = #{id} AND deleted = 0 FOR UPDATE")
    ServiceRequestEntity lockById(@Param("id") Long id);

    // uk_work_order_request 保证每条申请最多关联一张有效工单。
    String WITH_ACTIVE_ORDER = """
            FROM service_request r
            LEFT JOIN work_order w ON w.request_id = r.id AND r.flow_type = 'REPAIR'
                AND w.deleted = 0 AND w.flow_archived = FALSE
            WHERE r.requester_id = #{userId} AND r.deleted = 0
            """;
    String MY_REQUESTS = WITH_ACTIVE_ORDER + "<if test='status != null'> AND r.status = #{status} </if>";
    String STATUS_GROUP = """
            CASE WHEN r.status IN ('COMPLETED', 'REJECTED', 'CANCELLED') THEN 'CLOSED'
                 WHEN w.status = 'PENDING_CONFIRMATION' THEN 'PENDING_CONFIRMATION'
                 ELSE 'IN_PROGRESS' END
            """;

    record GroupCount(String groupCode, long amount) {}

    @Select("<script> SELECT " + STATUS_GROUP + " AS group_code, COUNT(*) AS amount "
            + MY_REQUESTS + " GROUP BY " + STATUS_GROUP + "</script>")
    List<GroupCount> countMyGroups(@Param("userId") Long userId, @Param("status") String status);

    @Select("<script> SELECT r.* " + MY_REQUESTS
            + "<if test='groupCode != null'> AND " + STATUS_GROUP + " = #{groupCode} </if>"
            + " ORDER BY r.submitted_at DESC, r.id DESC LIMIT #{limit} OFFSET #{offset} </script>")
    List<ServiceRequestEntity> pageMyRequests(@Param("userId") Long userId, @Param("status") String status,
                                              @Param("groupCode") String groupCode,
                                              @Param("limit") int limit, @Param("offset") long offset);
}
