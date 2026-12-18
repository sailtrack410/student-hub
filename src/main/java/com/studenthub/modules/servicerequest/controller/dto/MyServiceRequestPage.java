package com.studenthub.modules.servicerequest.controller.dto;

import java.util.List;
import java.util.Map;

/** total 是当前分组条数，groupCounts 在同一用户及原始 status 范围内统计全部分组。 */
public record MyServiceRequestPage(long pageNum, long pageSize, long total,
                                   List<ServiceRequestSummaryResponse> records,
                                   Map<String, Long> groupCounts) {
}
