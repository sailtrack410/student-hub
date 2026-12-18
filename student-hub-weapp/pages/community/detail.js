const api = require('../../utils/api');
const config = require('../../utils/config');
const { resourceUrl, thumbnailUrl } = require('../../utils/resource');
const format = require('../../utils/format');
const { uploadImage } = require('../../utils/request');
const app = getApp();

Page({
  data: { post: null, comments: [], commentText: '', submitting: false, commentSort: 'hot', commentImages: [], replyTarget: null, hasMore: false, loading: false, loadFailed: false, expandedContents: {} },

  onLoad(options) { this.postId = options.id; },
  onShow() { if (app.ensureLogin()) this.loadDetail(); },

  async loadDetail() {
    const requestId = this.detailRequest = (this.detailRequest || 0) + 1;
    this.setData({ loadFailed: false });
    try {
      const detail = await api.getCommunityPost(this.postId);
      if (requestId !== this.detailRequest) return;
      this.setData({ post: this.formatPost(detail.post) });
      await this.resetComments();
    } catch (error) {
      if (requestId === this.detailRequest) this.setData({ loadFailed: true });
    }
  },

  resetComments() {
    this.pages = new Map();
    this.setData({ comments: [], expandedContents: {}, hasMore: false });
    return this.loadComments();
  },

  onReachBottom() { if (this.data.hasMore) return this.loadComments(); },
  loadMore() { return this.loadComments(); },
  expandReplies(event) { return this.loadComments(event.currentTarget.dataset.id); },

  async loadComments(parentCommentId) {
    const pages = this.pages;
    const key = String(parentCommentId || 'root');
    const page = pages.get(key) || { next: 1, more: true, rows: [] };
    if (page.loading || !page.more) return;
    pages.set(key, page);
    page.loading = true;
    page.failed = false;
    this.renderComments();
    try {
      const pageSize = parentCommentId ? 10 : 20;
      const result = await api.pageCommunityComments(this.postId, {
        parentCommentId, sort: this.data.commentSort, pageNum: page.next, pageSize
      });
      if (this.pages !== pages) return;
      if (!Array.isArray(result.records) || result.total == null) throw Error('评论数据不完整');
      const seen = new Set(page.rows.map(row => String(row.commentId)));
      const rows = result.records.filter(row => !seen.has(String(row.commentId))).map(item => ({
        ...item,
        avatarSrc: item.avatarUrl ? resourceUrl(item.avatarUrl) : `${config.assetBaseUrl}/mascot/mascot-avatar.jpg`,
        imageUrls: (item.imageUrls || []).map(resourceUrl),
        thumbnailUrls: (item.thumbnailUrls || []).map(resourceUrl),
        createdAtText: format.formatTime(item.createdAt), longText: this.isLongComment(item.content)
      }));
      page.rows.push(...rows);
      page.remaining = Math.max(0, Number(result.total) - page.next * Number(result.pageSize || pageSize));
      page.more = result.records.length > 0 && page.remaining > 0;
      page.next++;
    } catch (error) {
      page.failed = true;
    } finally {
      page.loading = false;
      if (this.pages === pages) this.renderComments();
    }
  },

  renderComments() {
    const root = this.pages.get('root');
    const comments = [];
    const append = row => {
      const id = String(row.commentId);
      comments.push({ ...row, expanded: !!this.data.expandedContents[id] });
      const replies = this.pages.get(id);
      if (replies) replies.rows.forEach(append);
      if (replies ? replies.more : row.replyCount > 0) {
        comments.push({ commentId: `more-${id}`, isMoreReplies: true, parentCommentId: id,
          loading: replies && replies.loading, failed: replies && replies.failed,
          hiddenReplyCount: (replies && replies.remaining) || row.replyCount });
      }
    };
    root.rows.forEach(append);
    this.setData({ comments, hasMore: root.more, loading: root.loading, commentFailed: root.failed });
  },

  formatPost(post) {
    const imageUrls = (post.imageUrls || []).map(resourceUrl);
    const thumbnailUrls = (post.thumbnailUrls || []).map(resourceUrl);
    return Object.assign({}, post, {
      avatarSrc: post.avatarUrl ? resourceUrl(post.avatarUrl) : `${config.assetBaseUrl}/mascot/mascot-avatar.jpg`,
      imageUrls,
      thumbUrls: thumbnailUrls.length ? thumbnailUrls : imageUrls.map(thumbnailUrl),
      createdAtText: format.formatTime(post.createdAt)
    });
  },

  onCommentInput(event) { this.setData({ commentText: event.detail.value }); },

  isLongComment(content) {
    const text = String(content || '');
    return text.split('\n').length > 5 || text.length > 180;
  },

  setCommentSort(event) {
    const commentSort = event.currentTarget.dataset.sort;
    if (!['hot', 'asc', 'desc'].includes(commentSort)) return;
    if (this.data.commentSort === commentSort) return;
    this.setData({ commentSort });
    return this.resetComments();
  },

  toggleCommentContent(event) {
    const commentId = event.currentTarget.dataset.id;
    const expandedContents = Object.assign({}, this.data.expandedContents, { [commentId]: !this.data.expandedContents[commentId] });
    const comments = this.data.comments.map((item) => item.commentId === commentId ? Object.assign({}, item, { expanded: expandedContents[commentId] }) : item);
    this.setData({ expandedContents, comments });
  },

  replyComment(event) {
    const comment = this.data.comments[Number(event.currentTarget.dataset.index)];
    if (!comment || comment.isMoreReplies) return;
    this.setData({ replyTarget: comment, commentText: `@${comment.authorName} ` });
  },

  async chooseCommentImage() {
    if (this.data.commentImages.length >= 3) return wx.showToast({ title: '最多添加 3 张图片', icon: 'none' });
    wx.chooseImage({ count: 3 - this.data.commentImages.length, sizeType: ['compressed'], sourceType: ['album', 'camera'],
      success: async ({ tempFilePaths }) => {
        try {
          const added = [];
          for (const path of tempFilePaths) {
            const stored = await uploadImage(path);
            added.push({ fileId: String(stored.fileId), path });
          }
          this.setData({ commentImages: this.data.commentImages.concat(added) });
        } catch (error) {}
      }
    });
  },

  removeCommentImage(event) {
    const index = Number(event.currentTarget.dataset.index);
    this.setData({ commentImages: this.data.commentImages.filter((_, i) => i !== index) });
  },

  async togglePostLike() {
    try { this.setData({ post: this.formatPost(await api.likeCommunityPost(this.postId)) }); } catch (error) {}
  },

  async toggleCommentLike(event) {
    const pages = this.pages;
    try {
      const updated = await api.likeCommunityComment(event.currentTarget.dataset.id);
      if (this.pages !== pages) return;
      const page = pages.get(String(updated.parentCommentId || 'root'));
      const row = page && page.rows.find(item => String(item.commentId) === String(updated.commentId));
      if (row) {
        Object.assign(row, { liked: updated.liked, likeCount: updated.likeCount });
        this.renderComments();
      }
    } catch (error) { wx.showToast({ title: '点赞失败', icon: 'none' }); }
  },

  onCommentLongPress(event) {
    const index = Number(event.currentTarget.dataset.index);
    const comment = this.data.comments[index];
    const user = app.globalData.user || {};
    const userId = user.userId || user.id;
    if (!comment || !this.data.post || String(userId) !== String(this.data.post.authorId)) return;
    wx.showActionSheet({ itemList: [comment.pinned ? '取消置顶' : '置顶评论', '删除评论'], success: async ({ tapIndex }) => {
      try {
        if (tapIndex === 0) {
          await api.pinCommunityComment(comment.commentId);
        } else {
          await api.deleteCommunityComment(comment.commentId);
        }
        await this.loadDetail();
      } catch (error) {}
    }});
  },

  goAuthor(event) { wx.navigateTo({ url: `/pages/community/author?id=${event.currentTarget.dataset.id}` }); },

  onShareAppMessage() {
    const post = this.data.post;
    return {
      title: post ? post.title : '校园社区',
      path: post ? `/pages/community/detail?id=${post.postId}` : '/pages/community/index'
    };
  },

  async submitComment() {
    const content = this.data.commentText.trim();
    if (!content) return wx.showToast({ title: '请输入评论内容', icon: 'none' });
    if (this.data.submitting) return;
    this.setData({ submitting: true });
    try {
      await api.commentCommunityPost(this.postId, content, this.data.replyTarget && this.data.replyTarget.commentId,
        this.data.commentImages.map((item) => item.fileId));
      this.setData({ commentText: '', commentImages: [], replyTarget: null });
      wx.showToast({ title: '评论成功', icon: 'success' });
      await this.loadDetail();
    } catch (error) {
      // 请求层已提示
    } finally {
      this.setData({ submitting: false });
    }
  },

  previewImages(event) {
    wx.previewImage({ current: event.currentTarget.dataset.url, urls: this.data.post.imageUrls });
  },

  onThumbError(event) {
    const index = Number(event.currentTarget.dataset.index);
    const post = this.data.post;
    if (!post || !post.imageUrls[index]) return;
    const thumbUrls = post.thumbUrls.slice();
    thumbUrls[index] = post.imageUrls[index];
    this.setData({ post: Object.assign({}, post, { thumbUrls }) });
  }
});
