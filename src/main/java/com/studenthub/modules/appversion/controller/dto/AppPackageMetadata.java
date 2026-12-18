package com.studenthub.modules.appversion.controller.dto;

import io.swagger.v3.oas.annotations.media.Schema;

/** 从已通过签名验证的 APK 读取，证书摘要按字典序排列并用逗号分隔。 */
@Schema(description = "APK 真实版本、包名与签名证书 SHA-256")
public record AppPackageMetadata(String packageName, Integer versionCode, String versionName,
                                 String signerSha256) {
}
