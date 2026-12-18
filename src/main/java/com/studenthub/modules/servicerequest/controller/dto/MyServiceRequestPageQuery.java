package com.studenthub.modules.servicerequest.controller.dto;

import com.studenthub.common.persistence.PageQuery;
import io.swagger.v3.oas.annotations.media.Schema;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;

@Schema(description = "我的申请分页查询")
public record MyServiceRequestPageQuery(
        @Schema(description = "页码，从 1 开始") @Min(1) Integer pageNum,
        @Schema(description = "每页条数，最大 100") @Min(1) @Max(100) Integer pageSize,
        @Schema(description = "按状态过滤，可选值 SUBMITTED/PROCESSING/COMPLETED/REJECTED/CANCELLED",
                nullable = true) String status,
        @Schema(description = "业务分组 ALL/IN_PROGRESS/PENDING_CONFIRMATION/CLOSED", nullable = true)
        String statusGroup) implements PageQuery {
}
