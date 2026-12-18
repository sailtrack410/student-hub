package com.studenthub.modules.appversion.controller;

import com.studenthub.common.Result;
import com.studenthub.modules.appversion.service.AppPackageUploadService;
import lombok.RequiredArgsConstructor;
import org.springframework.web.bind.annotation.*;

@RestController
@RequiredArgsConstructor
public class AppPackageVerificationController {
    private final AppPackageUploadService uploads;
    @PostMapping("/api/public/app-version/uploads/callback")
    public Result<Void> callback(@RequestHeader(value = "X-Release-Timestamp", required = false) String timestamp,
                                 @RequestHeader(value = "X-Release-Signature", required = false) String signature,
                                 @RequestBody byte[] body) {
        uploads.callback(timestamp, signature, body);
        return Result.success();
    }
}
