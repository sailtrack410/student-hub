package com.studenthub.modules.aichat.controller.dto;

import io.swagger.v3.oas.annotations.media.Schema;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.NotBlank;
import com.studenthub.modules.aichat.enums.AiModelType;

@Schema(description = "设置类型默认模型请求（modelId 为空表示清除该类型默认）")
public record AiDefaultModelSetRequest(
        @Schema(description = "模型 ID，为空清除默认", nullable = true) Long modelId,
        @Schema(description = "模型功能：CHAT/VISION/ASR/TTS/EMBEDDING/RERANK")
        @NotBlank @Pattern(regexp = AiModelType.CODE_PATTERN, message = "模型功能仅支持 CHAT/VISION/ASR/TTS/EMBEDDING/RERANK") String typeCode) {
}
