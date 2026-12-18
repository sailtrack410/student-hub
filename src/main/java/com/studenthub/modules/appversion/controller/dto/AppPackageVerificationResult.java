package com.studenthub.modules.appversion.controller.dto;

public record AppPackageVerificationResult(String taskId, String bucket, String objectKey,
        String etag, long size, String status, String sha256, AppPackageMetadata metadata, String errorMessage) {}
