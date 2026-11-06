package com.studenthub.modules.rag.service;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.studenthub.modules.aichat.intent.AiIntentMatch;
import com.studenthub.modules.rag.config.RagProperties;
import com.studenthub.modules.rag.entity.KnowledgeBaseEntity;
import com.studenthub.modules.rag.mapper.KnowledgeBaseMapper;
import com.studenthub.modules.rag.mapper.KnowledgeDocumentMapper;
import com.studenthub.modules.rag.util.KnowledgeBaseIntents;
import com.studenthub.service.AiChatService;
import com.studenthub.modules.file.service.FileStorageService;
import org.junit.jupiter.api.Test;
import org.springframework.jdbc.core.JdbcTemplate;

import java.math.BigDecimal;
import java.util.HashSet;
import java.util.List;
import java.util.Set;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;

class KnowledgeBaseIntentRoutingTest {

    @Test
    void mapsClassifiedIntentToKnowledgeRoute() {
        assertEquals("CERT-ENROLL", AiIntentMatch.serviceAction("CERT-ENROLL", "在读证明申请").knowledgeRouteCode());
        assertEquals("SCHEDULE", AiIntentMatch.scheduleWeek().knowledgeRouteCode());
        assertEquals("MY_REQUESTS", AiIntentMatch.myRequests(null).knowledgeRouteCode());
        assertEquals("GENERAL", AiIntentMatch.fallback().knowledgeRouteCode());
    }

    @Test
    void retrievesOnlyMatchingBasesAndCreatesOneQueryEmbedding() {
        var bases = mock(KnowledgeBaseMapper.class);
        var documents = mock(KnowledgeDocumentMapper.class);
        var files = mock(FileStorageService.class);
        var parser = mock(KnowledgeDocumentParser.class);
        var embeddings = mock(EmbeddingService.class);
        var retrieval = mock(RetrievalService.class);
        var chat = mock(AiChatService.class);
        var properties = new RagProperties();
        properties.setEnabled(true);
        var service = new KnowledgeBaseService(bases, documents, files, parser, embeddings,
                retrieval, chat, properties, new ObjectMapper(), mock(JdbcTemplate.class));

        var general = base(1L, "GENERAL");
        var certificate = base(2L, "CERT-ENROLL");
        var shared = base(3L, "ALL");
        when(bases.selectList(any())).thenReturn(List.of(general, certificate, shared));
        when(embeddings.embed("在读证明怎么申请")).thenReturn(
                new EmbeddingService.EmbeddingResult(List.of(0.1, 0.2), "test-embedding"));
        when(retrieval.retrieve(anyList(), anyString(), anyList(), anyInt(), any()))
                .thenReturn(List.of());

        service.assistantContext("在读证明怎么申请", 1000, "CERT-ENROLL");

        verify(embeddings, times(1)).embed("在读证明怎么申请");
        var selected = org.mockito.ArgumentCaptor.forClass(List.class);
        verify(retrieval, times(2)).retrieve(selected.capture(), eq("在读证明怎么申请"),
                anyList(), anyInt(), any());
        assertEquals(Set.of(List.of(2L), List.of(3L)), new HashSet<>(selected.getAllValues()));
    }

    @Test
    void campusScopeAndPerBaseBudgetExcludeForeignAndOversizedChunks() {
        var bases=mock(KnowledgeBaseMapper.class);
        var embeddings=mock(EmbeddingService.class);
        var retrieval=mock(RetrievalService.class);
        var props=new RagProperties();props.setEnabled(true);
        var service=new KnowledgeBaseService(bases,mock(KnowledgeDocumentMapper.class),mock(FileStorageService.class),
                mock(KnowledgeDocumentParser.class),embeddings,retrieval,mock(AiChatService.class),props,new ObjectMapper(),mock(JdbcTemplate.class));
        var global=base(1L,"ALL");var own=base(2L,"GENERAL");own.setCampusId(1L);own.setRagTokenBudget(100);
        var foreign=base(3L,"GENERAL");foreign.setCampusId(2L);
        when(bases.selectList(any())).thenReturn(List.of(global,own,foreign));
        when(embeddings.embed(anyString())).thenReturn(new EmbeddingService.EmbeddingResult(List.of(0.1),"test"));
        var shortHit=new com.studenthub.modules.rag.controller.dto.RagTestResponse.RagHit(1L,1L,"通用指南",1,null,null,"真实材料",0.9,0,0,null,null);
        var longHit=new com.studenthub.modules.rag.controller.dto.RagTestResponse.RagHit(2L,2L,"校区指南",1,null,null,"超长".repeat(1000),1,0,0,null,null);
        when(retrieval.retrieve(eq(List.of(1L)),anyString(),anyList(),anyInt(),any())).thenReturn(List.of(shortHit));
        when(retrieval.retrieve(eq(List.of(2L)),anyString(),anyList(),anyInt(),any())).thenReturn(List.of(longHit));
        var result=service.assistantContext("问题",1000,"GENERAL",1L);
        assertEquals(List.of(shortHit),result.hits());
        verify(retrieval,never()).retrieve(eq(List.of(3L)),anyString(),anyList(),anyInt(),any());
        assertEquals(List.of(),service.assistantContext("问题",1,"GENERAL",1L).hits());
        service.assistantContext("问题",1000,"GENERAL",null);
        verify(retrieval,times(2)).retrieve(eq(List.of(2L)),anyString(),anyList(),anyInt(),any());
    }

    private KnowledgeBaseEntity base(Long id, String intent) {
        var base = new KnowledgeBaseEntity();
        base.setId(id);
        base.setEnabled(true);
        base.setAssistantEnabled(true);
        base.setAssistantIntents(KnowledgeBaseIntents.serialize(List.of(intent)));
        base.setTopK(5);
        base.setRagTokenBudget(3000);
        base.setScoreThreshold(new BigDecimal("0.30"));
        return base;
    }
}
