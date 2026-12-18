const api = require('../../utils/api');
const format = require('../../utils/format');
const app = getApp();

Page({
  data: {
    records: [],
    pageNum: 1,
    hasMore: true,
    loaded: false
  },

  onShow() {
    this.reload();
  },

  onPullDownRefresh() {
    this.reload().finally(() => wx.stopPullDownRefresh());
  },

  onReachBottom() {
    if (this.data.hasMore) {
      this.loadPage(this.data.pageNum + 1);
    }
  },

  async reload() {
    this.setData({ pageNum: 1, records: [], hasMore: true });
    await this.loadPage(1);
  },

  async loadPage(pageNum) {
    try {
      const page = await api.pageNotifications({ pageNum, pageSize: 10 });
      const records = page.records.map((item) => Object.assign({}, item, {
        unread: !item.read,
        timeText: format.formatTime(item.createdAt)
      }));
      this.setData({
        records: pageNum === 1 ? records : this.data.records.concat(records),
        pageNum,
        hasMore: records.length >= 10,
        loaded: true
      });
    } catch (error) {
      this.setData({ loaded: true });
    }
  },

  async onItemTap(event) {
    const item = this.data.records[event.currentTarget.dataset.index];
    if (!item || this.opening) return;
    this.opening = true;
    try {
      const target = await api.resolveNotificationTarget(item.notificationId);
      if (!target) return;
      const path = target.type === 'SERVICE_REQUEST' ? 'request'
        : target.type === 'WORK_ORDER' ? 'order' : null;
      if (path && !/^[1-9]\d*$/.test(String(target.id))) {
        wx.showToast({ title: '关联记录暂不可用', icon: 'none' });
        return;
      }
      if (item.unread) {
        try {
          await api.markNotificationRead(item.notificationId);
          const index = this.data.records.findIndex(row => row.notificationId === item.notificationId);
          if (index >= 0) this.setData({ [`records[${index}].unread`]: false });
          app.refreshCommunityUnread();
        } catch (error) {
          wx.showToast({ title: '标记已读失败', icon: 'none' });
        }
      }
      if (path) wx.navigateTo({ url: `/pages/${path}/detail?id=${target.id}` });
    } catch (error) {
      // 解析失败由请求层提示，保留未读状态。
    } finally {
      this.opening = false;
    }
  },

  async markAll() {
    try {
      await api.markAllNotificationsRead();
      app.refreshCommunityUnread();
      wx.showToast({ title: '已全部标记', icon: 'success' });
      this.reload();
    } catch (error) {
      // 请求层已提示
    }
  }
});
