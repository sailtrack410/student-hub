package com.studenthub.modules.rag.controller.dto;
import com.studenthub.modules.rag.entity.KnowledgeBaseEntity;
import com.studenthub.modules.rag.util.KnowledgeBaseIntents;
import java.math.BigDecimal;
import java.time.LocalDateTime;
import java.util.List;
public record KnowledgeBaseResponse(Long id, String name, String description, String visibility, Boolean enabled,
        Integer chunkSize, Integer chunkOverlap, Integer topK, BigDecimal scoreThreshold, String systemPrompt,
        Integer documentCount, Integer chunkCount,
        Boolean assistantEnabled, Integer ragTokenBudget, Integer assistantPriority, List<String> assistantIntents, Long campusId,
        LocalDateTime createdAt, LocalDateTime updatedAt) {
    public static KnowledgeBaseResponse from(KnowledgeBaseEntity e) { return new KnowledgeBaseResponse(e.getId(),e.getName(),e.getDescription(),e.getVisibility(),e.getEnabled(),e.getChunkSize(),e.getChunkOverlap(),e.getTopK(),e.getScoreThreshold(),e.getSystemPrompt(),e.getDocumentCount(),e.getChunkCount(),
                e.getAssistantEnabled(), e.getRagTokenBudget(), e.getAssistantPriority(), KnowledgeBaseIntents.parse(e.getAssistantIntents()), e.getCampusId(),
                e.getCreatedAt(),e.getUpdatedAt()); }
}
