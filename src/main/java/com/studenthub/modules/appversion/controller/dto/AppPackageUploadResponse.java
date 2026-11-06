package com.studenthub.modules.appversion.controller.dto;

import com.studenthub.integration.storage.OssBinaryStorage;
import java.util.List;

public record AppPackageUploadResponse(String id, String status, String fileName, Long fileSize,
        long partSize, List<OssBinaryStorage.UploadPart> parts, String errorMessage, AppVersionResponse version) {}
