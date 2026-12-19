const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const { Script } = require('node:vm');

const root = path.resolve(__dirname, '../../student-hub-weapp');
const files = fs.readdirSync(root, { recursive: true, withFileTypes: true })
  .filter(entry => entry.isFile())
  .map(entry => path.relative(root, path.join(entry.parentPath, entry.name)).split(path.sep).join('/'))
  .filter(file => !file.startsWith('node_modules/') && file !== 'project.private.config.json');
const read = file => fs.readFileSync(path.join(root, file), 'utf8');
const config = file => JSON.parse(read(file));

function checkBundle(name) {
  for (const ext of ['js', 'json', 'wxml']) {
    assert.ok(files.includes(`${name}.${ext}`), `Missing ${name}.${ext}`);
  }
}

test('WeChat scripts parse and local component references resolve', () => {
  for (const file of files) {
    if (file.endsWith('.js')) new Script(read(file), { filename: file });
    if (!file.endsWith('.json')) continue;
    const components = config(file).usingComponents || {};
    for (const ref of Object.values(components)) {
      if (ref.startsWith('plugin://')) continue;
      const bundle = path.posix.join(ref.startsWith('/') ? '' : path.posix.dirname(file), ref.replace(/^\//, ''));
      checkBundle(bundle);
      assert.equal(config(`${bundle}.json`).component, true, bundle);
    }
  }
});

test('Every page, tab destination and icon exists with exact filename casing', () => {
  const { pages, tabBar } = config('app.json');
  assert.ok(pages.length > 0);
  assert.equal(new Set(pages).size, pages.length, 'Duplicate page registration');
  pages.forEach(checkBundle);
  for (const tab of tabBar.list) {
    assert.ok(pages.includes(tab.pagePath), tab.pagePath);
    for (const icon of [tab.iconPath, tab.selectedIconPath]) assert.ok(files.includes(icon), icon);
  }
});

test('Certificate copies are emitted as a number and cleared as null', t => {
  let methods;
  t.after(() => { delete global.Component; });
  global.Component = definition => { methods = definition.methods; };
  require(path.join(root, 'components/form-renderer/index.js'));
  const values = [];
  const component = {
    ...methods, data: { fields: [] }, setData(patch) { Object.assign(this.data, patch); },
    triggerEvent(event, detail) { if (event === 'change') values.push(detail.value); },
  };
  component.buildFields([{ key: 'copies', type: 'number', required: true, min: 1, max: 5 }]);
  for (const value of ['2', '']) component.onInput({ currentTarget: { dataset: { index: 0 } }, detail: { value } });
  assert.deepEqual(values.slice(-2), [{ copies: 2 }, { copies: null }]);
});

test('applications reuse the key only for an unchanged retry', async () => {
  const sent = [];
  let page;
  new Script(read('pages/service/apply.js')).runInNewContext({
    Page(definition) { page = definition; }, getApp: () => ({}), wx: {showToast() {}},
    require: () => ({async submitRequest(body, key) { sent.push(key); throw Error('response lost'); }})
  });
  page.setData = patch => Object.assign(page.data,patch);
  page.itemId=3001;
  page.data.schema=[{key:'copies',label:'份数',type:'number',min:1,max:5,required:true}];
  page.formData={copies:2};
  await page.handleSubmit(); await page.handleSubmit();
  assert.ok(sent[0]); assert.equal(sent[0],sent[1]);
  page.formData={copies:3}; await page.handleSubmit(); assert.notEqual(sent[1],sent[2]);
  for (const copies of [null,0,2.5,6,'abc']) { page.formData={copies}; await page.handleSubmit(); }
  assert.equal(sent.length,3);
  page.loadItem=()=>{}; page.again(); page.formData={copies:3};
  await page.handleSubmit(); assert.notEqual(sent[2],sent[3]);
});

test('application detail honors labels, empty actions and independent confirmation actions', async () => {
  let page, raw;
  new Script(read('pages/request/detail.js')).runInNewContext({
    Page(definition) { page = definition; },
    require(name) {
      if (name.endsWith('/api')) return {getRequestDetail: async () => raw};
      if (name.endsWith('/format')) return require(path.join(root,'utils/format.js'));
      return {resourceUrl: s => s};
    }
  });
  page.setData = patch => Object.assign(page.data, patch);
  raw = {flowType:'LEAVE_APPROVAL', status:'PROCESSING', statusLabel:'已批准，待销假', availableActions:[]};
  await page.loadDetail();
  assert.equal(page.data.detail.statusText,raw.statusLabel);
  assert.equal(page.data.detail.canCancel,false);
  assert.equal(page.data.detail.processNodes.find(step => step.current).title,raw.statusLabel);
  raw = {flowType:'MANUAL', itemCode:'CERT-ENROLL', status:'PROCESSING', businessStatus:'READY_FOR_PICKUP',
    statusLabel:'待领取', pickupLocation:'教务大厅', pickupTime:'工作日上午',
    timeline:[{action:'ACCEPT'}, {action:'PICKUP_READY', comment:'领取地点已更新'}]};
  await page.loadDetail();
  assert.equal(page.data.detail.pickupLocation, '教务大厅');
  assert.equal(page.data.detail.processNodes.find(step => step.current).title, '待领取');
  assert.equal(page.data.detail.canConfirmWorkOrder, false);
  raw.status = 'COMPLETED'; raw.businessStatus = 'COMPLETED'; raw.statusLabel = '已完成';
  await page.loadDetail();
  assert.equal(page.data.detail.processNodes.some(step => step.current), false);
  assert.equal(page.data.detail.processNodes[2].title, '已通知领取');
  assert.equal(page.data.detail.processNodes.at(-1).title, '已完成');
  Object.assign(raw, {businessStatus:'PICKED_UP', statusLabel:'已领取', availableActions:[],
    pickedUpAt:'2026-12-18T10:15:00'});
  raw.timeline.push({action:'CONFIRM_PICKUP', operatorName:'教务老师'});
  await page.loadDetail();
  const receipt = page.data.detail.processNodes.at(-1);
  assert.equal(receipt.title, '已领取');
  assert.equal(receipt.done, true);
  assert.equal(receipt.operatorName, '教务老师');
  assert.match(receipt.timeText, /10:15/);
  assert.equal(page.data.detail.canEvaluate, false);
  raw = {status:'PROCESSING',workOrder:{status:'PENDING_CONFIRMATION',orderId:8},availableActions:['REJECT_COMPLETION','URGE']};
  await page.loadDetail();
  assert.equal(page.data.detail.canConfirmWorkOrder,false);
  assert.equal(page.data.detail.canRejectWorkOrder,true);
  assert.equal(page.data.detail.canUrge,true);
  raw = {status:'COMPLETED',availableActions:[]}; await page.loadDetail();
  assert.equal(page.data.detail.canEvaluate,false);
  raw = {status:'SUBMITTED'}; await page.loadDetail();
  assert.equal(page.data.detail.canCancel,true);
});

test('notification opens the resolved request, keeps long IDs and leaves missing targets unread', async () => {
  const events = [];
  let page, missing = false;
  const api = {
    resolveNotificationTarget: async id => {
      events.push(`resolve:${id}`);
      if (missing) throw Error('不可用');
      return {type: 'SERVICE_REQUEST', id: '2118571337790509058'};
    },
    markNotificationRead: async id => events.push(`read:${id}`)
  };
  new Script(read('pages/notification/list.js')).runInNewContext({
    getApp: () => ({refreshCommunityUnread() {}}),
    Page(definition) { page = definition; },
    require: () => api,
    wx: {navigateTo: ({url}) => events.push(url), showToast() {}}
  });
  page.setData = patch => Object.assign(page.data, patch);
  page.data.records = [1,2].map(id => ({notificationId:String(id), unread:true, relatedType:'WORK_ORDER', relatedId:'9'}));
  await page.onItemTap({currentTarget:{dataset:{index:0}}});
  assert.deepEqual(events, ['resolve:1', 'read:1', '/pages/request/detail?id=2118571337790509058']);
  missing = true;
  await page.onItemTap({currentTarget:{dataset:{index:1}}});
  assert.deepEqual(events.slice(3), ['resolve:2']);
});

test('home shows the priority request and retains it only on a failed refresh for the same user', async () => {
  let page, response;
  const app = {isLoggedIn: () => true, globalData: {user: {userId:'student'}}};
  const routes = [];
  new Script(read('pages/home/index.js')).runInNewContext({
    getApp: () => app,
    Page(definition) { page = definition; },
    require: name => name.endsWith('/format') ? require(path.join(root,'utils/format.js'))
      : {getHomeDashboard: async () => response},
    wx: {navigateTo: ({url}) => routes.push(url)}
  });
  page.setData = patch => Object.assign(page.data, patch);
  page.requestOwner = 'student';
  response = {inProgressRequest: {requestId:'101', currentStatus:'PROCESSING', statusLabel:'待验收', itemName:'报修'}};
  await page.loadLatestRequest();
  assert.equal(page.data.latestRequest.statusText, '待验收');
  page.goRequestDetail();
  assert.deepEqual(routes, ['/pages/request/detail?id=101']);
  response = {unavailableSections:['requests']};
  await page.loadLatestRequest();
  assert.equal(page.data.requestFailed,true);
  assert.equal(page.data.latestRequest.requestId,'101');
  response = {inProgressRequest:null};
  await page.loadLatestRequest();
  assert.equal(page.data.latestRequest,null);
  assert.equal(page.data.requestFailed,false);
  response = {inProgressRequest: {requestId:'102', statusLabel:'待审批'}};
  const previous = page.loadLatestRequest();
  app.globalData.user = {userId:'other'};
  await previous;
  assert.equal(page.data.latestRequest, null);
});

test('comment paging ignores stale sort results, retries the same page and nests direct replies', async () => {
  let page, release, fail = true;
  const api = {
    getCommunityPost: async () => ({post: {postId: '123', commentCount: 103}}),
    async pageCommunityComments(id, query) {
      assert.equal(id, '123');
      if (query.sort === 'hot') return new Promise(resolve => { release = resolve; });
      if (query.parentCommentId) return {records: [{commentId:'33', parentCommentId:'2'}], total: 1};
      if (query.pageNum === 1) return {records:[{commentId:'2', replyCount:1}], total:2, pageSize:1};
      assert.equal(query.pageNum, 2);
      if (fail) { fail = false; throw Error('offline'); }
      return {records:[{commentId:'3'}], total:2, pageSize:1};
    }
  };
  new Script(read('pages/community/detail.js')).runInNewContext({
    getApp: () => ({}), Page(p) { page = p; },
    require: key => key.endsWith('/api') ? api : {formatTime: () => '', resourceUrl: v => v, thumbnailUrl: v => v}
  });
  page.setData = patch => Object.assign(page.data, patch);
  page.onLoad({id:'123'});
  const old = page.loadDetail();
  await new Promise(resolve => setImmediate(resolve));
  await page.setCommentSort({currentTarget: {dataset: {sort: 'desc'}}});
  release({records:[{commentId:'stale'}], total:1});
  await old;
  assert.equal(page.data.comments[0].commentId,'2');
  await page.expandReplies({currentTarget:{dataset:{id:'2'}}});
  await page.onReachBottom();
  assert.equal(page.data.commentFailed, true);
  await Promise.all([page.loadMore(), page.loadMore()]);
  assert.deepEqual(Array.from(page.data.comments, c => c.commentId), ['2','33','3']);
  assert.equal(page.data.hasMore, false);
  assert.equal(page.data.commentFailed, false);
});
