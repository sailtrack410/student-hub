package com.studenthub.modules.community.mapper;

import com.baomidou.mybatisplus.core.mapper.BaseMapper;
import com.studenthub.modules.community.entity.CommunityDirectMessageEntity;
import org.apache.ibatis.annotations.Mapper;
import org.apache.ibatis.annotations.Param;
import org.apache.ibatis.annotations.Select;
import org.apache.ibatis.annotations.Update;

import java.util.List;
import java.util.Map;

@Mapper
public interface CommunityDirectMessageMapper extends BaseMapper<CommunityDirectMessageEntity> {
    record UnreadByPeer(Long senderId, Long cnt) {}

    @Select("""
            SELECT * FROM (
                SELECT * FROM community_direct_message
                WHERE campus_id = #{campusId} AND deleted = 0
                  AND ((sender_id = #{userId} AND receiver_id = #{withUserId})
                    OR (sender_id = #{withUserId} AND receiver_id = #{userId}))
                ORDER BY created_at DESC, id DESC
                LIMIT 200
            ) recent
            ORDER BY created_at ASC, id ASC
            """)
    List<CommunityDirectMessageEntity> conversation(@Param("campusId") Long campusId,
                                                     @Param("userId") Long userId,
                                                     @Param("withUserId") Long withUserId);

    @Select("SELECT * FROM community_direct_message WHERE campus_id = #{campusId} AND deleted = 0 "
            + "AND (sender_id = #{userId} OR receiver_id = #{userId}) ORDER BY created_at DESC LIMIT 200")
    List<CommunityDirectMessageEntity> contacts(@Param("campusId") Long campusId, @Param("userId") Long userId);

    @Select("SELECT COUNT(*) FROM community_direct_message WHERE campus_id = #{campusId} "
            + "AND receiver_id = #{userId} AND deleted = 0 AND read_at IS NULL")
    long unreadCount(@Param("campusId") Long campusId, @Param("userId") Long userId);

    @Select("SELECT sender_id AS senderId, COUNT(*) AS cnt FROM community_direct_message "
            + "WHERE campus_id = #{campusId} AND receiver_id = #{userId} AND deleted = 0 AND read_at IS NULL "
            + "GROUP BY sender_id")
    List<UnreadByPeer> unreadByPeer(@Param("campusId") Long campusId, @Param("userId") Long userId);

    @Update("UPDATE community_direct_message SET delivered_at = COALESCE(delivered_at, CURRENT_TIMESTAMP) "
            + "WHERE id = #{messageId} AND receiver_id = #{receiverId} AND deleted = 0")
    int markDelivered(@Param("messageId") Long messageId, @Param("receiverId") Long receiverId);

    @Update("UPDATE community_direct_message SET read_at = CURRENT_TIMESTAMP, "
            + "delivered_at = COALESCE(delivered_at, CURRENT_TIMESTAMP) "
            + "WHERE id = #{messageId} AND receiver_id = #{receiverId} AND deleted = 0 AND read_at IS NULL")
    int markReadById(@Param("messageId") Long messageId, @Param("receiverId") Long receiverId);

    @Update("UPDATE community_direct_message SET read_at = CURRENT_TIMESTAMP, "
            + "delivered_at = COALESCE(delivered_at, CURRENT_TIMESTAMP) "
            + "WHERE campus_id = #{campusId} AND receiver_id = #{userId} AND sender_id = #{withUserId} "
            + "AND deleted = 0 AND read_at IS NULL")
    int markConversationRead(@Param("campusId") Long campusId, @Param("userId") Long userId,
                             @Param("withUserId") Long withUserId);
}
