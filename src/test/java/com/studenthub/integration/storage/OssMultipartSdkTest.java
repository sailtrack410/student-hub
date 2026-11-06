package com.studenthub.integration.storage;

import com.studenthub.modules.file.config.FileProperties;
import com.sun.net.httpserver.HttpServer;
import org.junit.jupiter.api.Test;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.atomic.AtomicReference;
import static org.junit.jupiter.api.Assertions.*;

/** Exercise real OSS SDK serialization: it sorts the supplied PartETag list in place. */
class OssMultipartSdkTest {
    @Test void completesAllPartsUsingRealSdkWithoutReadingApk() throws Exception {
        var server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        var completed = new AtomicReference<String>();
        server.createContext("/", exchange -> {
            String xml;
            if ("GET".equals(exchange.getRequestMethod())) {
                xml = "<ListPartsResult><Bucket>fixture</Bucket><Key>package.apk</Key><UploadId>upload</UploadId><PartNumberMarker>0</PartNumberMarker><NextPartNumberMarker>1</NextPartNumberMarker><MaxParts>1000</MaxParts><IsTruncated>false</IsTruncated><Part><PartNumber>1</PartNumber><LastModified>2026-11-05T00:00:00.000Z</LastModified><ETag>fixture-etag</ETag><Size>16</Size></Part></ListPartsResult>";
            } else {
                assertEquals("POST", exchange.getRequestMethod());
                completed.set(new String(exchange.getRequestBody().readAllBytes(), StandardCharsets.UTF_8));
                xml = "<CompleteMultipartUploadResult><Location>fixture</Location><Bucket>fixture</Bucket><Key>package.apk</Key><ETag>fixture-etag</ETag></CompleteMultipartUploadResult>";
            }
            byte[] bytes = xml.getBytes(StandardCharsets.UTF_8);
            exchange.getResponseHeaders().set("Content-Type", "application/xml");
            exchange.sendResponseHeaders(200, bytes.length);exchange.getResponseBody().write(bytes);exchange.close();
        });
        server.start();
        var properties = new FileProperties();
        properties.setOssEndpoint("http://127.0.0.1:" + server.getAddress().getPort());
        properties.setOssBucket("fixture");properties.setOssAccessKeyId("fixture-id");properties.setOssAccessKeySecret("fixture-secret");
        var storage = new OssBinaryStorage(properties);
        try {
            storage.completeReleaseUpload("package.apk", "upload", 16, 8 * 1024 * 1024);
            assertNotNull(completed.get());assertTrue(completed.get().contains("<PartNumber>1</PartNumber>"));
        } finally { storage.close();server.stop(0); }
    }
}
