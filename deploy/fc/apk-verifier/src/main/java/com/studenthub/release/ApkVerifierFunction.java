package com.studenthub.release;

import com.aliyun.fc.runtime.Context;
import com.aliyun.fc.runtime.StreamRequestHandler;
import com.aliyun.oss.OSS;
import com.aliyun.oss.OSSClientBuilder;
import com.aliyun.oss.ClientBuilderConfiguration;
import com.aliyun.oss.model.GetObjectRequest;
import com.android.apksig.ApkVerifier;
import com.android.apksig.internal.apk.AndroidBinXmlParser;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;

import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;
import java.io.*;
import java.net.*;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.security.MessageDigest;
import java.time.Instant;
import java.util.*;
import java.util.zip.ZipFile;

/** 完整 APK 仅在 OSS 与同地域 FC 之间传输；业务服务器只收到签名后的 JSON。 */
public class ApkVerifierFunction implements StreamRequestHandler {
    private static final ObjectMapper JSON = new ObjectMapper();
    private static final long MAX_SIZE = 300L * 1024 * 1024;
    private static final String PREFIX = "static/packages/direct/";

    @Override
    public void handleRequest(InputStream input, OutputStream output, Context context) throws IOException {
        JsonNode event = JSON.readTree(input);
        var credentials = context.getExecutionCredentials();
        var configuration = new ClientBuilderConfiguration();
        configuration.setConnectionTimeout(10000); configuration.setSocketTimeout(60000);
        OSS oss = new OSSClientBuilder().build(required("OSS_INTERNAL_ENDPOINT"), credentials.getAccessKeyId(),
                credentials.getAccessKeySecret(), credentials.getSecurityToken(), configuration);
        int processed = 0;
        try {
            for (JsonNode item : event.path("events")) {
                String bucket = item.path("oss").path("bucket").path("name").asText();
                String key = URLDecoder.decode(item.path("oss").path("object").path("key").asText(), StandardCharsets.UTF_8.name());
                if (!bucket.equals(required("OSS_BUCKET")) || !key.matches(PREFIX + "[0-9a-f-]{36}/package\\.apk")) continue;
                process(oss, bucket, key, context); processed++;
            }
            output.write(JSON.writeValueAsBytes(Map.of("processed", processed)));
        } finally { oss.shutdown(); }
    }

    private void process(OSS oss, String bucket, String key, Context context) throws IOException {
        var info = oss.getSimplifiedObjectMeta(bucket, key);
        String taskId = key.substring(PREFIX.length(), PREFIX.length() + 36);
        var result = new LinkedHashMap<String, Object>();
        result.put("taskId", taskId); result.put("bucket", bucket); result.put("objectKey", key);
        result.put("etag", info.getETag()); result.put("size", info.getSize());
        if (info.getSize() <= 0 || info.getSize() > MAX_SIZE) {
            result.put("status", "FAILED"); result.put("errorMessage", "安装包大小超出限制");
        } else {
            Path temporary = Files.createTempFile("apk-verify-", ".apk");
            try {
                var request = new GetObjectRequest(bucket, key);
                request.setMatchingETagConstraints(Collections.singletonList(info.getETag()));
                var object = oss.getObject(request);
                MessageDigest digest;
                try { digest = MessageDigest.getInstance("SHA-256"); }
                catch (Exception exception) { throw new IOException(exception); }
                long bytes = 0;
                try (InputStream stream = object.getObjectContent(); OutputStream file = Files.newOutputStream(temporary)) {
                    byte[] buffer = new byte[64 * 1024]; int count;
                    while ((count = stream.read(buffer)) >= 0) {
                        bytes += count;
                        if (bytes > info.getSize() || bytes > MAX_SIZE) throw new IOException("Object size changed");
                        file.write(buffer, 0, count); digest.update(buffer, 0, count);
                    }
                }
                if (bytes != info.getSize()) throw new IOException("Incomplete OSS download");
                result.put("sha256", hex(digest.digest()));
                try {
                    result.put("metadata", inspect(temporary)); result.put("status", "READY");
                } catch (Exception invalidApk) {
                    result.put("status", "FAILED"); result.put("errorMessage", "APK 解析或签名验证失败");
                }
            } finally { Files.deleteIfExists(temporary); }
        }
        callback(result);
        context.getLogger().info("APK verification task=" + taskId + " status=" + result.get("status")
                + " bytes=" + info.getSize() + " endpoint=OSS_INTERNAL");
    }

    public static Map<String, Object> inspect(Path apk) throws Exception {
        var verification = new ApkVerifier.Builder(apk.toFile()).build().verify();
        if (!verification.isVerified() || verification.getSignerCertificates().isEmpty()) throw new IOException("Invalid signature");
        String packageName = null, versionName = null; Integer versionCode = null;
        try (ZipFile zip = new ZipFile(apk.toFile())) {
            var entry = zip.getEntry("AndroidManifest.xml");
            if (entry == null || entry.getSize() > 4 * 1024 * 1024) throw new IOException("Invalid manifest");
            byte[] bytes;
            try (InputStream input = zip.getInputStream(entry)) { bytes = input.readNBytes(4 * 1024 * 1024 + 1); }
            if (bytes.length > 4 * 1024 * 1024) throw new IOException("Manifest too large");
            var parser = new AndroidBinXmlParser(ByteBuffer.wrap(bytes));
            while (parser.next() != AndroidBinXmlParser.EVENT_END_DOCUMENT) {
                if (parser.getEventType() != AndroidBinXmlParser.EVENT_START_ELEMENT || parser.getDepth() != 1
                        || !"manifest".equals(parser.getName())) continue;
                for (int i = 0; i < parser.getAttributeCount(); i++) {
                    String name = parser.getAttributeName(i), ns = parser.getAttributeNamespace(i);
                    if ("package".equals(name) && (ns == null || ns.isEmpty())) packageName = parser.getAttributeStringValue(i);
                    if (!"http://schemas.android.com/apk/res/android".equals(ns)) continue;
                    if ("versionCode".equals(name)) versionCode = parser.getAttributeIntValue(i);
                    if ("versionCodeMajor".equals(name) && parser.getAttributeIntValue(i) != 0) throw new IOException("Version overflow");
                    if ("versionName".equals(name) && parser.getAttributeValueType(i) == AndroidBinXmlParser.VALUE_TYPE_STRING)
                        versionName = parser.getAttributeStringValue(i);
                }
                break;
            }
        }
        if (packageName == null || packageName.length() > 255 || versionCode == null || versionCode < 1
                || versionName == null || versionName.isBlank() || versionName.length() > 32) throw new IOException("Invalid version");
        var signers = new TreeSet<String>();
        for (var certificate : verification.getSignerCertificates())
            signers.add(hex(MessageDigest.getInstance("SHA-256").digest(certificate.getEncoded())));
        String fingerprints = String.join(",", signers);
        if (fingerprints.length() > 1024) throw new IOException("Too many signers");
        return Map.of("packageName", packageName, "versionCode", versionCode, "versionName", versionName, "signerSha256", fingerprints);
    }

    private void callback(Map<String, Object> result) throws IOException {
        byte[] body = JSON.writeValueAsBytes(result);
        for (int attempt = 0; attempt < 3; attempt++) {
            HttpURLConnection connection = null;
            try {
                String timestamp = String.valueOf(Instant.now().getEpochSecond());
                Mac mac = Mac.getInstance("HmacSHA256");
                mac.init(new SecretKeySpec(required("CALLBACK_SECRET").getBytes(StandardCharsets.UTF_8), "HmacSHA256"));
                mac.update((timestamp + "\n").getBytes(StandardCharsets.UTF_8));
                connection = (HttpURLConnection) new URL(required("CALLBACK_URL")).openConnection();
                connection.setConnectTimeout(10000); connection.setReadTimeout(20000); connection.setRequestMethod("POST");
                connection.setDoOutput(true); connection.setFixedLengthStreamingMode(body.length);
                connection.setRequestProperty("Content-Type", "application/json");
                connection.setRequestProperty("X-Release-Timestamp", timestamp);
                connection.setRequestProperty("X-Release-Signature", hex(mac.doFinal(body)));
                try (OutputStream stream = connection.getOutputStream()) { stream.write(body); }
                int status = connection.getResponseCode();
                if (status >= 200 && status < 300) return;
                throw new IOException("Callback HTTP " + status);
            } catch (Exception exception) {
                if (attempt == 2) throw new IOException("Verification callback failed", exception);
                try { Thread.sleep(1000L * (attempt + 1)); } catch (InterruptedException interrupted) {
                    Thread.currentThread().interrupt(); throw new IOException(interrupted);
                }
            } finally { if (connection != null) connection.disconnect(); }
        }
    }

    private static String required(String name) {
        String value = System.getenv(name);
        if (value == null || value.isBlank()) throw new IllegalStateException("Missing configuration: " + name);
        return value;
    }
    private static String hex(byte[] bytes) {
        StringBuilder text = new StringBuilder(bytes.length * 2);
        for (byte value : bytes) text.append(String.format("%02x", value & 0xff));
        return text.toString();
    }

    /** 本地构建验证入口，使用与云端相同的签名及 Manifest 解析代码。 */
    public static void main(String[] args) throws Exception {
        System.out.println(JSON.writeValueAsString(inspect(Path.of(args[0]))));
    }
}
