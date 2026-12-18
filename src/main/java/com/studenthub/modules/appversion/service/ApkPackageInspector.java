package com.studenthub.modules.appversion.service;

import com.android.apksig.ApkVerifier;
import com.android.apksig.internal.apk.AndroidBinXmlParser;
import com.studenthub.exception.BusinessException;
import com.studenthub.common.ErrorCode;
import com.studenthub.modules.appversion.controller.dto.AppPackageMetadata;
import org.springframework.stereotype.Component;

import java.nio.ByteBuffer;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.HexFormat;
import java.util.zip.ZipFile;

/** apksig 固定版本的二进制 XML 解析器仅封装于此，升级依赖时需运行真实 APK 回归。 */
@Component
public class ApkPackageInspector {
    private static final int MAX_MANIFEST_BYTES = 4 * 1024 * 1024;
    private static final String ANDROID_NS = "http://schemas.android.com/apk/res/android";

    public AppPackageMetadata inspect(Path apk) {
        try {
            String packageName = null, versionName = null;
            Integer versionCode = null;
            try (ZipFile zip = new ZipFile(apk.toFile())) {
                var entry = zip.getEntry("AndroidManifest.xml");
                if (entry == null || entry.getSize() > MAX_MANIFEST_BYTES) throw invalid("APK 缺少有效的 AndroidManifest.xml");
                byte[] manifest;
                try (var input = zip.getInputStream(entry)) { manifest = input.readNBytes(MAX_MANIFEST_BYTES + 1); }
                if (manifest.length > MAX_MANIFEST_BYTES) throw invalid("APK Manifest 过大");
                var parser = new AndroidBinXmlParser(ByteBuffer.wrap(manifest));
                while (parser.next() != AndroidBinXmlParser.EVENT_END_DOCUMENT) {
                    if (parser.getEventType() != AndroidBinXmlParser.EVENT_START_ELEMENT
                            || parser.getDepth() != 1 || !"manifest".equals(parser.getName())) continue;
                    for (int i = 0; i < parser.getAttributeCount(); i++) {
                        String name = parser.getAttributeName(i), ns = parser.getAttributeNamespace(i);
                        if ("package".equals(name) && (ns == null || ns.isEmpty())) packageName = parser.getAttributeStringValue(i);
                        if (!ANDROID_NS.equals(ns)) continue;
                        if ("versionName".equals(name) && parser.getAttributeValueType(i) == AndroidBinXmlParser.VALUE_TYPE_STRING)
                            versionName = parser.getAttributeStringValue(i);
                        if ("versionCode".equals(name)) versionCode = parser.getAttributeIntValue(i);
                        if ("versionCodeMajor".equals(name) && parser.getAttributeIntValue(i) != 0)
                            throw invalid("APK 构建号超出当前支持的整数范围");
                    }
                    break;
                }
            }
            if (packageName == null || packageName.isBlank() || packageName.length() > 255
                    || versionCode == null || versionCode <= 0 || versionName == null || versionName.isBlank()
                    || versionName.length() > 32) throw invalid("APK 需包含包名、正整数 versionCode 和文本 versionName（不超过 32 字）");
            var verification = new ApkVerifier.Builder(apk.toFile()).build().verify();
            if (!verification.isVerified() || verification.getSignerCertificates().isEmpty())
                throw invalid("APK 签名验证失败，请上传已签名且完整的安装包");
            var fingerprints = new ArrayList<String>();
            for (var certificate : verification.getSignerCertificates()) {
                fingerprints.add(HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(certificate.getEncoded())));
            }
            String signers = String.join(",", fingerprints.stream().distinct().sorted().toList());
            if (signers.length() > 1024) throw invalid("APK 签名证书数量过多");
            return new AppPackageMetadata(packageName, versionCode, versionName, signers);
        } catch (BusinessException exception) {
            throw exception;
        } catch (Exception exception) {
            throw invalid("APK 解析或签名验证失败，请检查安装包是否完整");
        }
    }

    private BusinessException invalid(String message) {
        return new BusinessException(ErrorCode.INVALID_PARAMETER, message);
    }
}
