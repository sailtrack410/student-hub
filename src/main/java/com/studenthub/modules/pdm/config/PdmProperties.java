package com.studenthub.modules.pdm.config;

import lombok.Data;
import org.springframework.boot.context.properties.ConfigurationProperties;

@Data
@ConfigurationProperties(prefix = "studenthub.pdm")
public class PdmProperties {
    /** Only server configuration may change the upstream; never taken from the imported link. */
    private String baseUrl = "https://pdm.mycc.edu.cn";
    private int connectTimeoutSeconds = 5;
    private int readTimeoutSeconds = 12;
    private int cacheSeconds = 60;
}
