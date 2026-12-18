const api = require('../../utils/api');
const app = getApp();

Page({
  data: {
    item: {},
    schema: [],
    formData: {},
    loading: false,
    submitted: null
  },

  onLoad(options) {
    const itemId = Number(options.itemId);
    if (!options.itemId || Number.isNaN(itemId) || itemId <= 0) {
      wx.showToast({ title: '服务参数缺失，请从服务列表重新进入', icon: 'none' });
      setTimeout(() => {
        wx.navigateBack({ fail: () => wx.switchTab({ url: '/pages/service/index' }) });
      }, 900);
      this.itemId = null;
      return;
    }
    this.itemId = itemId;
    this.itemLoaded = false;
  },

  onShow() {
    if (!app.ensureLogin()) {
      return;
    }
    if (!this.itemId || this.data.submitted || this.itemLoaded) {
      return;
    }
    this.loadItem();
  },

  async loadItem() {
    try {
      const item = await api.getServiceItem(this.itemId);
      this.setData({ item, schema: item.formSchema || [] });
      this.itemLoaded = true;
    } catch (error) {
      // 请求层已提示
    }
  },

  /** 查看该服务的办事指南 */
  goGuide() {
    if (this.itemId) {
      wx.navigateTo({ url: `/pages/service/detail?id=${this.itemId}` });
    }
  },

  onFormChange(event) {
    this.formData = event.detail.value;
    this.setData({ formData: this.formData });
  },

  async handleSubmit() {
    if (!this.itemId || this.data.loading || this.data.submitted) {
      return;
    }
    // 必填项前置校验，给出更友好的提示
    const formData = this.formData || {};
    for (const field of this.data.schema) {
      const fieldValue = formData[field.key];
      const empty = fieldValue === undefined || fieldValue === null || fieldValue === '';
      if (field.required && empty) {
        wx.showToast({ title: `请填写「${field.label}」`, icon: 'none' });
        return;
      }
      if (field.type === 'number' && !empty && (!Number.isSafeInteger(fieldValue) ||
          (field.min != null && fieldValue < field.min) || (field.max != null && fieldValue > field.max))) {
        const range = field.min != null && field.max != null ? `${field.min} 至 ${field.max} 之间的` : '';
        wx.showToast({ title: `「${field.label}」应为${range}整数`, icon: 'none' });
        return;
      }
    }
    this.setData({ loading: true });
    try {
      const body = { itemId: Number(this.itemId), formData };
      const fingerprint = JSON.stringify(body);
      if (this.lastSubmission !== fingerprint) {
        this.lastSubmission = fingerprint;
        this.submissionKey = `${Date.now()}-${Math.random().toString(36).slice(2, 10)}`;
      }
      const detail = await api.submitRequest(body, this.submissionKey);
      this.setData({ submitted: detail });
      wx.showToast({ title: '提交成功', icon: 'success' });
    } catch (error) {
      // 请求层已提示
    } finally {
      this.setData({ loading: false });
    }
  },

  goDetail() {
    wx.redirectTo({ url: `/pages/request/detail?id=${this.data.submitted.requestId}` });
  },

  again() {
    this.lastSubmission = null;
    this.submissionKey = null;
    this.formData = {};
    this.itemLoaded = false;
    this.setData({ submitted: null, formData: {}, schema: [] });
    this.loadItem();
  }
});
