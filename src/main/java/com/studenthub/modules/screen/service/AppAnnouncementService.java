package com.studenthub.modules.screen.service;

import com.studenthub.common.*;
import com.studenthub.exception.BusinessException;
import com.studenthub.modules.screen.entity.ScreenNoticeEntity;
import com.studenthub.modules.screen.mapper.ScreenNoticeMapper;
import com.studenthub.modules.delivery.DeliveryOutboxService;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.transaction.annotation.Transactional;
import com.baomidou.mybatisplus.core.conditions.query.LambdaQueryWrapper;
import java.util.*;

@Service @RequiredArgsConstructor
public class AppAnnouncementService {
    private final ScreenNoticeMapper notices;
    private final JdbcTemplate jdbc;
    private final DeliveryOutboxService outbox;
    public record Announcement(Long id, String title, String type, String typeText, String summary,
            String content, String coverImageUrl, String publishDate, String author, boolean read) {}
    public PageResult<Announcement> page(Long userId, int pageNum, int pageSize) {
        var p = notices.selectPage(new com.baomidou.mybatisplus.extension.plugins.pagination.Page<>(Math.max(1,pageNum), Math.min(50,Math.max(1,pageSize))),
                visible().orderByDesc(ScreenNoticeEntity::getPublishDate).orderByDesc(ScreenNoticeEntity::getId));
        var readIds = new HashSet<>(jdbc.queryForList("SELECT notice_id FROM app_announcement_read WHERE user_id=?",Long.class,userId));
        return PageResult.of(p.getCurrent(),p.getSize(),p.getTotal(),p.getRecords().stream().map(n->view(n,readIds.contains(n.getId()))).toList());
    }
    public Announcement detail(Long userId,Long id) {
        var n=requireVisible(id);
        boolean read=jdbc.queryForObject("SELECT COUNT(*) FROM app_announcement_read WHERE user_id=? AND notice_id=?",Long.class,userId,id)>0;
        return view(n,read);
    }
    @Transactional public void read(Long userId,Long id) {
        requireVisible(id);
        jdbc.update("INSERT INTO app_announcement_read(user_id,notice_id) VALUES (?,?) ON DUPLICATE KEY UPDATE read_at=read_at",userId,id);
        changed(userId);
    }
    @Transactional public void readAll(Long userId) {
        jdbc.update("INSERT INTO app_announcement_read(user_id,notice_id) SELECT ?,n.id FROM screen_notice n WHERE n.channel='APP' AND n.publish_status='PUBLISHED' AND NOT EXISTS (SELECT 1 FROM app_announcement_read r WHERE r.user_id=? AND r.notice_id=n.id) ON DUPLICATE KEY UPDATE read_at=read_at",userId,userId);
        changed(userId);
    }
    public long unread(Long userId) {
        return jdbc.queryForObject("SELECT COUNT(*) FROM screen_notice n WHERE n.channel='APP' AND n.publish_status='PUBLISHED' AND NOT EXISTS (SELECT 1 FROM app_announcement_read r WHERE r.notice_id=n.id AND r.user_id=?)",Long.class,userId);
    }
    private void changed(Long userId) {outbox.enqueueRealtime("announcement-read:"+UUID.randomUUID(),userId,"UNREAD_CHANGED",Map.of());}
    private LambdaQueryWrapper<ScreenNoticeEntity> visible(){return new LambdaQueryWrapper<ScreenNoticeEntity>().eq(ScreenNoticeEntity::getChannel,"APP").eq(ScreenNoticeEntity::getPublishStatus,"PUBLISHED");}
    private ScreenNoticeEntity requireVisible(Long id) {
        var n=notices.selectOne(visible().eq(ScreenNoticeEntity::getId,id));
        if(n==null)throw new BusinessException(ErrorCode.NOT_FOUND,"公告不存在或已下线");return n;
    }
    private Announcement view(ScreenNoticeEntity n,boolean read) {
        String type=switch(n.getNoticeType()){case "NEWS"->"要闻";case "ACTIVITY"->"活动";default->"通知";};
        return new Announcement(n.getId(),n.getTitle(),n.getNoticeType(),type,n.getSummary(),n.getContent(),n.getCoverImageUrl(),n.getPublishDate()==null?null:n.getPublishDate().toString(),n.getAuthor(),read);
    }
}
