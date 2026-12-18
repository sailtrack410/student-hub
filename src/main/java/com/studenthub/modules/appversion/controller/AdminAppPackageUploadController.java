package com.studenthub.modules.appversion.controller;

import com.studenthub.common.Result;
import com.studenthub.modules.appversion.controller.dto.AppPackageUploadRequest;
import com.studenthub.modules.appversion.controller.dto.AppPackageUploadResponse;
import com.studenthub.modules.appversion.service.AppPackageUploadService;
import jakarta.validation.Valid;
import io.swagger.v3.oas.annotations.Operation;
import lombok.RequiredArgsConstructor;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;
import java.util.Map;

@RestController
@RequestMapping("/api/admin/app-versions")
@RequiredArgsConstructor
@PreAuthorize("hasAuthority('platform:all') or hasAuthority('system:user:manage')")
public class AdminAppPackageUploadController {
    private final AppPackageUploadService uploads;
    @GetMapping("/upload-settings")
    public Result<Map<String, Boolean>> settings() { return Result.success(Map.of("enabled", uploads.enabled())); }
    @PostMapping("/uploads")
    @Operation(operationId="appPackageUploadCreate")
    public Result<AppPackageUploadResponse> create(@RequestBody @Valid AppPackageUploadRequest request) {
        return Result.success(uploads.create(request));
    }
    @GetMapping("/uploads/{id}")
    public Result<AppPackageUploadResponse> get(@PathVariable String id) { return Result.success(uploads.get(id)); }
    @PostMapping("/uploads/{id}/urls")
    @Operation(operationId="appPackageUploadUrls")
    public Result<AppPackageUploadResponse> urls(@PathVariable String id) { return Result.success(uploads.urls(id)); }
    @PostMapping("/uploads/{id}/complete")
    @Operation(operationId="appPackageUploadComplete")
    public Result<AppPackageUploadResponse> complete(@PathVariable String id) { return Result.success(uploads.complete(id)); }
    @DeleteMapping("/uploads/{id}")
    @Operation(operationId="appPackageUploadCancel")
    public Result<Void> cancel(@PathVariable String id) { uploads.cancel(id); return Result.success(); }
}
