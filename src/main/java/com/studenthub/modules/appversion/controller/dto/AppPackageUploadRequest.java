package com.studenthub.modules.appversion.controller.dto;

import jakarta.validation.constraints.*;

public record AppPackageUploadRequest(
        @NotBlank @Size(max = 128) String fileName,
        @NotNull @Min(1) @Max(314572800) Long fileSize,
        @Pattern(regexp = "[A-Za-z0-9_-]{1,32}") String channel,
        Long targetVersionId) {}
