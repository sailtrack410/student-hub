package com.studenthub.modules.appversion.controller.dto;

import io.swagger.v3.oas.annotations.media.Schema;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;

@Schema(description = "独立维护版本说明与更新策略，不改变安装包或版本标识")
public record AppVersionMetadataRequest(
        @Size(max = 4000) String updateLog,
        @NotNull Boolean forceUpdate,
        @NotNull @Min(0) Integer minSupportedVersionCode) {
}
