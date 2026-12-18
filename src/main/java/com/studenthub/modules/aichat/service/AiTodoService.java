package com.studenthub.modules.aichat.service;
import com.studenthub.common.ErrorCode;
import com.studenthub.exception.BusinessException;
import com.studenthub.modules.aichat.mapper.*;
import com.studenthub.modules.aichat.controller.dto.AiActionResponse;
import com.studenthub.modules.delivery.DeliveryOutboxService;
import com.baomidou.mybatisplus.core.toolkit.IdWorker;
import com.fasterxml.jackson.databind.ObjectMapper;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.transaction.annotation.Transactional;
import java.util.*;
import java.time.LocalDateTime;

@Service @RequiredArgsConstructor
public class AiTodoService {
    private final JdbcTemplate jdbc;
    private final AiMessageMapper messages;
    private final AiConversationMapper conversations;
    private final ObjectMapper json;
    private final DeliveryOutboxService outbox;
    public record Todo(Long id,String title,AiActionResponse action,String state,LocalDateTime createdAt,LocalDateTime completedAt) {}
    public List<Todo> list(Long userId){return list(userId,1);}
    public List<Todo> list(Long userId,int page){return jdbc.query("SELECT * FROM ai_todo WHERE user_id=? ORDER BY CASE WHEN state='OPEN' THEN 0 ELSE 1 END,created_at DESC,id DESC LIMIT 200 OFFSET ?",this::view,userId,(Math.max(1,page)-1)*200);}
    private Todo view(java.sql.ResultSet r,int i) throws java.sql.SQLException {
        return new Todo(r.getLong("id"),r.getString("title"),action(r.getString("action_json")),r.getString("state"),r.getTimestamp("created_at").toLocalDateTime(),r.getTimestamp("completed_at")==null?null:r.getTimestamp("completed_at").toLocalDateTime());
    }
    @Transactional public Todo add(Long userId,Long messageId,int index) {
        var message=messages.selectById(messageId);
        var conversation=message==null?null:conversations.selectById(message.getConversationId());
        if(conversation==null || !userId.equals(conversation.getUserId()) || !"ASSISTANT".equals(message.getRole()) || !"OK".equals(message.getStatus()))throw new BusinessException(ErrorCode.NOT_FOUND,"AI消息不存在");
        AiActionResponse a;
        try {var actions=json.readTree(message.getActions());if(index<0 || index>=actions.size())throw new IllegalArgumentException();a=json.treeToValue(actions.get(index),AiActionResponse.class);}catch(Exception ex){throw new BusinessException(ErrorCode.INVALID_PARAMETER,"该消息没有可加入的操作");}
        if(!Set.of("SCHEDULE","GRADES","GRADE","SERVICE_APPLY","REQUEST_LIST","REQUEST_DETAIL").contains(a.type()))throw new BusinessException(ErrorCode.INVALID_PARAMETER,"不支持加入待办的操作");
        try {
            jdbc.update("INSERT INTO ai_todo(id,user_id,message_id,action_index,title,action_json) VALUES(?,?,?,?,?,?) ON DUPLICATE KEY UPDATE id=id",
                    IdWorker.getId(),userId,messageId,index,a.label(),json.writeValueAsString(a));
        } catch(com.fasterxml.jackson.core.JsonProcessingException ex){throw new IllegalStateException(ex);}
        changed(userId);
        return jdbc.queryForObject("SELECT * FROM ai_todo WHERE user_id=? AND message_id=? AND action_index=?",this::view,userId,messageId,index);
    }
    @Transactional public void state(Long userId,Long id,String state) {
        if(!Set.of("OPEN","DONE").contains(state))throw new BusinessException(ErrorCode.INVALID_PARAMETER,"状态仅支持OPEN/DONE");
        if(jdbc.update("UPDATE ai_todo SET state=?,completed_at=? WHERE id=? AND user_id=?",state,"DONE".equals(state)?LocalDateTime.now():null,id,userId)!=1)throw new BusinessException(ErrorCode.NOT_FOUND,"待办不存在");
        changed(userId);
    }
    public long pending(Long userId){return jdbc.queryForObject("SELECT COUNT(*) FROM ai_todo WHERE user_id=? AND state='OPEN'",Long.class,userId);}
    private AiActionResponse action(String value){try{return json.readValue(value,AiActionResponse.class);}catch(Exception ex){throw new IllegalStateException("待办操作数据异常",ex);}}
    private void changed(Long userId){outbox.enqueueRealtime("ai-todo:"+UUID.randomUUID(),userId,"UNREAD_CHANGED",Map.of());}
}
