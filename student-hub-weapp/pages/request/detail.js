const api = require('../../utils/api');
const { resourceUrl } = require('../../utils/resource');
const format = require('../../utils/format');

// 表单字段 key → 展示名
const FIELD_LABELS = {
  faultType: '故障类型',
  description: '问题描述',
  expectDate: '期望上门日期',
  photos: '现场照片',
  location: '具体位置',
  leaveType: '请假类型',
  startDate: '开始日期',
  endDate: '结束日期',
  reason: '请假事由',
  materials: '请假材料',
  activityName: '活动名称',
  venue: '申请场地',
  useDate: '使用日期',
  purpose: '用途',
  copies: '份数',
  remark: '备注',
  questionType: '咨询类型',
  contactPhone: '联系方式',
  address: '报修地址'
};

Page({
  data: {
    detail: null,
    formPairs: [],
    confirming: false
  },

  onLoad(options) {
    this.requestId = options.id;
  },

  onShow() {
    this.loadDetail();
  },

  async loadDetail() {
    try {
      const raw = await api.getRequestDetail(this.requestId);
      const status = format.requestStatus(raw.status);
      const formPairs = [];
      if (raw.formData && typeof raw.formData === 'object') {
        Object.keys(raw.formData).forEach((key) => {
          const value = raw.formData[key];
          // 图片字段：后端已替换为带签名的访问路径
          if (Array.isArray(value) && value.length && typeof value[0] === 'string'
              && (value[0].indexOf('/api/') === 0 || value[0].indexOf('https://') === 0)) {
            formPairs.push({
              key,
              label: FIELD_LABELS[key] || key,
              images: value.map(resourceUrl),
              valueText: ''
            });
            return;
          }
          formPairs.push({
            key,
            label: FIELD_LABELS[key] || key,
            images: [],
            valueText: Array.isArray(value) ? value.join('、') : String(value)
          });
        });
      }
      const hasActions = Object.prototype.hasOwnProperty.call(raw, 'availableActions');
      const allowed = (action, fallback) => hasActions
        ? Array.isArray(raw.availableActions) && raw.availableActions.includes(action) : fallback;
      const pending = Boolean(raw.workOrder && String(raw.workOrder.status || '').trim().toUpperCase() === 'PENDING_CONFIRMATION');
      const detail = Object.assign({}, raw, {
        timeline: Array.isArray(raw.timeline) ? raw.timeline : [],
        statusText: raw.statusLabel || status.text,
        statusTheme: status.theme,
        workOrder: raw.workOrder ? Object.assign({}, raw.workOrder, {
          status: String(raw.workOrder.status || '').trim().toUpperCase(),
          statusText: format.orderStatus(raw.workOrder.status).text,
          statusTheme: format.orderStatus(raw.workOrder.status).theme,
          arrivalPhotoUrl: raw.workOrder.arrivalPhotoUrl ? resourceUrl(raw.workOrder.arrivalPhotoUrl) : '',
          completionPhotoUrl: raw.workOrder.completionPhotoUrl ? resourceUrl(raw.workOrder.completionPhotoUrl) : '',
          completionPhotoUrls: (raw.workOrder.completionPhotoUrls || []).map(resourceUrl)
        }) : null,
        processNodes: buildProcessNodes(raw),
        canCancel: allowed('CANCEL', ['SUBMITTED','PROCESSING'].includes(raw.status)),
        canUrge: allowed('URGE', false),
        canEvaluate: allowed('EVALUATE', raw.status === 'COMPLETED' && !raw.evaluation),
        canConfirmWorkOrder: Boolean(raw.workOrder) && allowed('CONFIRM', pending),
        canRejectWorkOrder: Boolean(raw.workOrder) && allowed('REJECT_COMPLETION', pending)
      });
      this.setData({ detail, formPairs });
    } catch (error) {
      // 请求层已提示
    }
  },

  previewFormImage(event) {
    const key = event.currentTarget.dataset.key;
    const pair = this.data.formPairs.find((item) => item.key === key);
    if (pair && pair.images.length) {
      wx.previewImage({ urls: pair.images });
    }
  },

  async onUrge() {
    if (!this.data.detail.canUrge || this.data.urging) return;
    this.setData({ urging: true });
    try {
      const result = await api.urgeRequest(this.requestId);
      wx.showToast({ title: result.message || (result.urged ? '已催办' : '请稍后再试'), icon: 'none' });
      await this.loadDetail();
    } catch (_) { /* 请求层已提示 */ }
    finally { this.setData({ urging: false }); }
  },

  onCancel() {
    if (!this.data.detail.canCancel) return;
    wx.showModal({
      title: '撤销申请',
      content: '撤销后本次办理将终止，确定继续吗？',
      confirmText: '撤销',
      confirmColor: '#DC2626',
      success: (res) => {
        if (res.confirm) {
          this.doCancel();
        }
      }
    });
  },

  async doCancel() {
    try {
      await api.cancelRequest(this.requestId, '用户主动撤销');
      wx.showToast({ title: '已撤销', icon: 'success' });
      this.loadDetail();
    } catch (error) {
      // 请求层已提示
    }
  },

  goEvaluate() {
    if (!this.data.detail.canEvaluate) return;
    wx.navigateTo({ url: `/pages/evaluation/index?requestId=${this.requestId}` });
  },

  confirmWorkOrder() {
    if (this.data.confirming) return;
    const order = this.data.detail && this.data.detail.workOrder;
    if (!order || !this.data.detail.canConfirmWorkOrder) {
      wx.showToast({ title: '当前工单还未到确认节点', icon: 'none' });
      return;
    }
    wx.showModal({ title: '确认完成', content: '确认维修已完成吗？确认后工单将正式办结。', confirmText: '确认', success: async (res) => {
      if (!res.confirm) return;
      this.setData({ confirming: true });
      try {
        await api.confirmWorkOrder(String(order.orderId));
        wx.showToast({ title: '已确认办结', icon: 'success' });
        await this.loadDetail();
      } catch (error) { /* 请求层已提示 */ }
      finally { this.setData({ confirming: false }); }
    } });
  },

  rejectWorkOrder() {
    if (this.data.confirming) return;
    const order = this.data.detail && this.data.detail.workOrder;
    if (!order || !this.data.detail.canRejectWorkOrder) {
      wx.showToast({ title: '当前工单还未到确认节点', icon: 'none' });
      return;
    }
    wx.showModal({ title: '退回处理', editable: true, placeholderText: '请填写需要重新处理的原因', success: async (res) => {
      if (!res.confirm || !res.content || !res.content.trim()) {
        if (res.confirm) wx.showToast({ title: '请填写退回原因', icon: 'none' });
        return;
      }
      this.setData({ confirming: true });
      try {
        await api.rejectWorkOrderConfirmation(String(order.orderId), res.content.trim());
        wx.showToast({ title: '已退回处理', icon: 'success' });
        await this.loadDetail();
      } catch (error) { /* 请求层已提示 */ }
      finally { this.setData({ confirming: false }); }
    } });
  }
});

function buildProcessNodes(raw) {
  const logs = Array.isArray(raw.timeline) ? raw.timeline : [];
  const order = raw.workOrder;
  const photoRequired = Boolean(order && order.photoWorkflowRequired);
  if (raw.flowType === 'LEAVE_APPROVAL') {
    const steps = [
      ['SUBMIT', '提交申请'], ['APPROVE', '审批通过'], ['LEAVE_CANCEL', '已销假']
    ];
    if (raw.status === 'REJECTED' || raw.status === 'CANCELLED') {
      steps.splice(1, 2, [raw.status === 'REJECTED' ? 'REJECT' : 'CANCEL', raw.statusLabel]);
    }
    const active = raw.status === 'SUBMITTED' ? 1 : raw.status === 'PROCESSING' ? 2 : steps.length;
    return steps.map(([key, title], index) => {
      const log = logs.find(entry => entry.action === key);
      return {
        key, title: index === active ? raw.statusLabel || title : title,
        done: index < active, current: index === active,
        timeText: log ? format.formatTime(log.createdAt) : '',
        operatorName: log && log.operatorName, comment: log && log.comment
      };
    });
  }
  const definitions = order
    ? (photoRequired
      ? [
        ['SUBMIT', '提交申请', ['SUBMIT']],
        ['DISPATCH', '已派单', ['DISPATCH']],
        ['START', '已接单', ['START']],
        ['ARRIVAL_PHOTO', '现场拍照', ['ARRIVAL_PHOTO']],
        ['COMPLETION_PHOTO', '完工拍照', ['COMPLETION_PHOTO']],
        ['CONFIRM', '报修人确认', ['CONFIRM', 'COMPLETE']]
      ]
      : [
        ['SUBMIT', '提交申请', ['SUBMIT']],
        ['DISPATCH', '已派单', ['DISPATCH']],
        ['START', '开始处理', ['START']],
        ['COMPLETE', '已办结', ['COMPLETE']]
      ])
    : [
      ['SUBMIT', '提交申请', ['SUBMIT']],
      ['PROCESSING', '处理中', ['ACCEPT', 'APPROVE', 'DISPATCH', 'START']],
      ['COMPLETE', '已完成', ['COMPLETE']]
    ];

  if (!order && raw.flowType === 'MANUAL' && raw.itemCode === 'CERT-ENROLL') {
    const ready = raw.businessStatus === 'READY_FOR_PICKUP';
    if (ready || logs.some(log => log.action === 'PICKUP_READY')) {
      definitions.splice(2, 0, ['PICKUP_READY', ready ? '待领取' : '已通知领取', ['PICKUP_READY']]);
    }
    if (raw.businessStatus === 'PICKED_UP') {
      definitions[definitions.length - 1] = ['CONFIRM_PICKUP', '已领取', ['CONFIRM_PICKUP']];
    }
    if (raw.status === 'CANCELLED' || raw.status === 'REJECTED') {
      const terminal = raw.status === 'CANCELLED' ? 'CANCEL' : 'REJECT';
      definitions.pop();
      if (!logs.some(log => log.action === 'ACCEPT')) definitions.splice(1, 1);
      definitions.push([terminal, raw.statusLabel, [terminal]]);
    }
  }

  const latestLogs = {};
  logs.forEach((log) => {
    const action = String(log.action || '').toUpperCase();
    latestLogs[action] = log;
  });

  const status = order ? String(order.status || '').toUpperCase() : String(raw.status || '').toUpperCase();
  const currentIndex = raw.businessStatus === 'READY_FOR_PICKUP' ? 2
    : !order && ['REJECTED', 'CANCELLED'].includes(status) && raw.itemCode === 'CERT-ENROLL' ? definitions.length - 1
    : order
    ? ({ PENDING_DISPATCH: 0, ASSIGNED: 2, PROCESSING: 2, ONSITE_PHOTO_RECORDED: 4,
      PENDING_CONFIRMATION: 5, COMPLETED: definitions.length - 1, REJECTED: 0, CANCELLED: 0 }[status] ?? 0)
    : ({ SUBMITTED: 0, PROCESSING: 1, COMPLETED: definitions.length - 1, REJECTED: 1, CANCELLED: 1 }[status] ?? 0);
  const completed = status === 'COMPLETED';

  return definitions.map((definition, index) => {
    const log = definition[2].map((action) => latestLogs[action]).find(Boolean);
    return {
      key: definition[0],
      title: definition[1],
      done: completed || index < currentIndex,
      current: !completed && index === currentIndex,
      timeText: definition[0] === 'CONFIRM_PICKUP' && raw.pickedUpAt
        ? format.formatTime(raw.pickedUpAt) : log ? format.formatTime(log.createdAt) : '',
      operatorName: log ? (log.operatorName || '') : '',
      comment: log ? (log.comment || '') : ''
    };
  });
}
