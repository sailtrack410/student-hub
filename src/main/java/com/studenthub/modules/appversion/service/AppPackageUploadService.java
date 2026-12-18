package com.studenthub.modules.appversion.service;

import com.baomidou.mybatisplus.core.conditions.query.LambdaQueryWrapper;
import com.baomidou.mybatisplus.core.conditions.update.LambdaUpdateWrapper;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.studenthub.common.ErrorCode;
import com.studenthub.exception.BusinessException;
import com.studenthub.integration.storage.OssBinaryStorage;
import com.studenthub.modules.appversion.controller.dto.*;
import com.studenthub.modules.appversion.entity.AppPackageUploadEntity;
import com.studenthub.modules.appversion.mapper.AppPackageUploadMapper;
import com.studenthub.modules.file.config.FileProperties;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;
import org.springframework.transaction.support.TransactionTemplate;

import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.time.Instant;
import java.time.LocalDateTime;
import java.util.HexFormat;
import java.util.List;
import java.util.UUID;

@Slf4j
@Service
@RequiredArgsConstructor
public class AppPackageUploadService {
    public static final long PART_SIZE = 8L * 1024 * 1024;
    public static final String PREFIX = "static/packages/direct/";
    private final AppPackageUploadMapper mapper;
    private final OssBinaryStorage storage;
    private final FileProperties files;
    private final AppVersionService versions;
    private final ObjectMapper json;
    private final TransactionTemplate transactions;
    @Value("${APP_RELEASE_DIRECT_UPLOAD_ENABLED:false}") private boolean enabled;
    @Value("${APP_RELEASE_CALLBACK_SECRET:}") private String callbackSecret;

    public boolean enabled() {
        return enabled && "oss".equals(files.normalizedStorage()) && callbackSecret.length() >= 32;
    }

    public AppPackageUploadResponse create(AppPackageUploadRequest request) {
        if (!enabled()) throw invalid("OSS 直传尚未配置");
        if (!request.fileName().toLowerCase(java.util.Locale.ROOT).endsWith(".apk")
                || request.fileName().contains("/") || request.fileName().contains("\\")
                || request.fileName().chars().anyMatch(Character::isISOControl)) throw invalid("请选择有效的 APK 文件");
        String channel = request.channel() == null ? "OFFICIAL" : request.channel().toUpperCase(java.util.Locale.ROOT);
        if (request.targetVersionId() != null) versions.requireUploadTarget(request.targetVersionId(), channel);
        var task = new AppPackageUploadEntity();
        task.setId(UUID.randomUUID().toString());
        task.setChannel(channel); task.setTargetVersionId(request.targetVersionId());
        task.setFileName(request.fileName()); task.setFileSize(request.fileSize());
        task.setObjectKey(PREFIX + task.getId() + "/package.apk"); task.setStatus("UPLOADING");
        task.setOssUploadId(storage.beginReleaseUpload(task.getObjectKey()));
        try { mapper.insert(task); }
        catch (RuntimeException exception) {
            storage.abortReleaseUpload(task.getObjectKey(), task.getOssUploadId()); throw exception;
        }
        return response(task, true);
    }

    public AppPackageUploadResponse get(String id) { return response(require(id), false); }

    public AppPackageUploadResponse urls(String id) {
        var task = require(id);
        if (!"UPLOADING".equals(task.getStatus())) throw invalid("该上传任务已结束");
        if (task.getCreatedAt().isBefore(LocalDateTime.now().minusHours(24))) throw invalid("上传任务已过期，请重新选择安装包");
        return response(task, true);
    }

    public AppPackageUploadResponse complete(String id) {
        var task = require(id);
        if (!"UPLOADING".equals(task.getStatus())) return response(task, false);
        try {
            storage.completeReleaseUpload(task.getObjectKey(), task.getOssUploadId(), task.getFileSize(), PART_SIZE);
        } catch (IllegalArgumentException exception) { throw invalid(exception.getMessage()); }
        catch (RuntimeException exception) {
            log.warn("OSS release multipart completion failed task={}", id, exception);
            // 合并可能已成功、但响应中断；仅 HEAD 确认，不经业务服务器读取 APK。
            try { if (storage.releaseObject(task.getObjectKey()).size() != task.getFileSize()) throw exception; }
            catch (RuntimeException headFailure) { throw invalid("安装包合并未完成，请重试"); }
        }
        mapper.update(null, new LambdaUpdateWrapper<AppPackageUploadEntity>()
                .eq(AppPackageUploadEntity::getId, id).eq(AppPackageUploadEntity::getStatus, "UPLOADING")
                .set(AppPackageUploadEntity::getStatus, "VERIFYING"));
        return get(id);
    }

    public void cancel(String id) {
        var task = require(id);
        if ("UPLOADING".equals(task.getStatus())) {
            try { storage.abortReleaseUpload(task.getObjectKey(), task.getOssUploadId()); }
            catch (RuntimeException exception) { throw invalid("取消上传失败，请重试"); }
        }
        mapper.update(null, new LambdaUpdateWrapper<AppPackageUploadEntity>()
                .eq(AppPackageUploadEntity::getId, id).in(AppPackageUploadEntity::getStatus, "UPLOADING", "VERIFYING", "FAILED")
                .set(AppPackageUploadEntity::getStatus, "CANCELLED"));
    }

    public void callback(String timestamp, String signature, byte[] body) {
        verifyCallback(timestamp, signature, body);
        AppPackageVerificationResult result;
        try { result = json.readValue(body, AppPackageVerificationResult.class); }
        catch (Exception exception) { throw invalid("校验结果格式不正确"); }
        var task = require(result.taskId());
        if (List.of("READY", "FAILED", "CANCELLED").contains(task.getStatus())) return;
        if (!task.getObjectKey().equals(result.objectKey()) || !files.getOssBucket().equals(result.bucket())
                || result.size() != task.getFileSize()) throw invalid("校验结果与上传任务不一致");
        var object = storage.releaseObject(task.getObjectKey());
        if (object.size() != result.size() || result.etag() == null || !object.etag().equalsIgnoreCase(result.etag()))
            throw invalid("OSS 安装包已变化，请重新上传");
        if ("FAILED".equals(result.status())) { fail(task.getId(), "APK 解析或签名验证失败，请检查安装包是否完整"); return; }
        validateResult(result);
        try {
            transactions.executeWithoutResult(status -> {
                var locked = mapper.selectOne(new LambdaQueryWrapper<AppPackageUploadEntity>()
                        .eq(AppPackageUploadEntity::getId, task.getId()).last("FOR UPDATE"));
                if (List.of("READY", "FAILED", "CANCELLED").contains(locked.getStatus())) return;
                var version = versions.attachVerifiedPackage(task.getTargetVersionId(), task.getChannel(), task.getFileName(),
                        task.getObjectKey(), task.getFileSize(), result.sha256(), result.metadata());
                locked.setStatus("READY"); locked.setVersionId(version.id());
                if (mapper.updateById(locked) != 1) throw invalid("上传任务状态已变化，请刷新查看");
            });
        } catch (BusinessException exception) { fail(task.getId(), exception.getMessage()); }
    }

    private void validateResult(AppPackageVerificationResult result) {
        var m = result.metadata();
        if (!"READY".equals(result.status()) || result.sha256() == null || !result.sha256().matches("[0-9a-f]{64}")
                || m == null || m.packageName() == null || !m.packageName().matches("[A-Za-z0-9_.]{1,255}")
                || m.versionCode() == null || m.versionCode() <= 0 || m.versionName() == null
                || m.versionName().isBlank() || m.versionName().length() > 32 || m.signerSha256() == null
                || m.signerSha256().length() > 1024 || !m.signerSha256().matches("[0-9a-f]{64}(,[0-9a-f]{64})*"))
            throw invalid("APK 校验结果不完整");
    }

    private void fail(String id, String message) {
        mapper.update(null, new LambdaUpdateWrapper<AppPackageUploadEntity>().eq(AppPackageUploadEntity::getId, id)
                .in(AppPackageUploadEntity::getStatus, "UPLOADING", "VERIFYING")
                .set(AppPackageUploadEntity::getStatus, "FAILED")
                .set(AppPackageUploadEntity::getErrorMessage, message.substring(0, Math.min(500, message.length()))));
    }

    private void verifyCallback(String timestamp, String signature, byte[] body) {
        try {
            if (callbackSecret.length() < 32 || body.length > 16384 || timestamp == null || signature == null
                    || Math.abs(Instant.now().getEpochSecond() - Long.parseLong(timestamp)) > 300) throw new IllegalArgumentException();
            Mac mac = Mac.getInstance("HmacSHA256");
            mac.init(new SecretKeySpec(callbackSecret.getBytes(StandardCharsets.UTF_8), "HmacSHA256"));
            mac.update((timestamp + "\n").getBytes(StandardCharsets.UTF_8));
            if (!MessageDigest.isEqual(mac.doFinal(body), HexFormat.of().parseHex(signature))) throw new IllegalArgumentException();
        } catch (Exception exception) { throw new BusinessException(ErrorCode.UNAUTHORIZED, "校验回调认证失败"); }
    }

    private AppPackageUploadEntity require(String id) {
        if (id == null) throw invalid("上传任务不存在");
        var task = mapper.selectById(id);
        if (task == null) throw new BusinessException(ErrorCode.NOT_FOUND, "上传任务不存在");
        return task;
    }

    private AppPackageUploadResponse response(AppPackageUploadEntity task, boolean urls) {
        var parts = urls ? storage.releaseUploadUrls(task.getObjectKey(), task.getOssUploadId(),
                (int) ((task.getFileSize() + PART_SIZE - 1) / PART_SIZE)) : List.<OssBinaryStorage.UploadPart>of();
        return new AppPackageUploadResponse(task.getId(), task.getStatus(), task.getFileName(), task.getFileSize(),
                PART_SIZE, parts, task.getErrorMessage(), task.getVersionId() == null ? null : versions.get(task.getVersionId()));
    }
    private BusinessException invalid(String message) { return new BusinessException(ErrorCode.INVALID_PARAMETER, message); }
}
