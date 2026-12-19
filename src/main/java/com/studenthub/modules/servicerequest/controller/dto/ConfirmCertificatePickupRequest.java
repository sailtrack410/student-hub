package com.studenthub.modules.servicerequest.controller.dto;

import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.PositiveOrZero;

public record ConfirmCertificatePickupRequest(
        @NotNull(message = "缺少申请版本，请刷新详情") @PositiveOrZero Integer version) {
}
