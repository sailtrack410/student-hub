package com.studenthub.modules.community.mapper;

import com.baomidou.mybatisplus.core.mapper.BaseMapper;
import com.studenthub.modules.community.entity.CommunityCommentEntity;
import org.apache.ibatis.annotations.Mapper;
import org.apache.ibatis.annotations.Param;
import org.apache.ibatis.annotations.Update;
import org.apache.ibatis.annotations.Select;

@Mapper
public interface CommunityCommentMapper extends BaseMapper<CommunityCommentEntity> {

    @Select("SELECT * FROM community_comment WHERE id = #{id} AND deleted = 0 FOR UPDATE")
    CommunityCommentEntity selectByIdForUpdate(@Param("id") Long id);

    record ReplyCount(Long parentId, Long total) {}

    @Select("""
            <script>
            SELECT parent_comment_id AS parentId, COUNT(*) AS total
            FROM community_comment
            WHERE post_id = #{postId} AND status = 'ENABLED' AND deleted = 0
              AND id NOT IN (SELECT target_id FROM community_report
                             WHERE target_type = 'COMMENT' AND reporter_id = #{viewerId})
              AND parent_comment_id IN
              <foreach collection="ids" item="id" open="(" separator="," close=")">#{id}</foreach>
            GROUP BY parent_comment_id
            </script>
            """)
    java.util.List<ReplyCount> countReplies(@Param("postId") Long postId, @Param("viewerId") Long viewerId,
                                            @Param("ids") java.util.List<Long> ids);

    /** D1 原子计数：并发点赞同评论时避免互相覆盖丢计数（下限钳 0） */
    @Update("UPDATE community_comment SET like_count = GREATEST(COALESCE(like_count, 0) + #{delta}, 0), "
            + "weight = GREATEST(COALESCE(weight, 0) + #{delta}, 0), version = version + 1, updated_at = CURRENT_TIMESTAMP "
            + "WHERE id = #{id} AND deleted = 0")
    int adjustLikeCount(@Param("id") Long id, @Param("delta") int delta);
}
