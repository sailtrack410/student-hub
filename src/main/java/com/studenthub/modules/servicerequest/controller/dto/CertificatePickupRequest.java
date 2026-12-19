package com.studenthub.modules.servicerequest.controller.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;

public record CertificatePickupRequest(
        @NotBlank(message = "请填写领取地点") @Size(max = 120, message = "领取地点最多 120 字") String pickupLocation,
        @NotBlank(message = "请填写领取时间") @Size(max = 120, message = "领取时间最多 120 字") String pickupTime,
        @Size(max = 120, message = "所需证件最多 120 字") String pickupRequirements) {
}
