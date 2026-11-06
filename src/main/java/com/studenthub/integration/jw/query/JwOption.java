package com.studenthub.integration.jw.query;

import io.swagger.v3.oas.annotations.media.Schema;

@Schema(description = "学校系统筛选选项")
public record JwOption(String code, String name) { }
