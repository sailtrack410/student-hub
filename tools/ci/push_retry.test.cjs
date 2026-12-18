const test = require('node:test');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const fs = require('node:fs');
const flush = () => new Promise(resolve => setImmediate(resolve));
function setup({ allowed = true, cancel = false, fail = false, auditFail = false } = {}) {
  const requests = [], errors = [], notifications = [];
  const api = {
    async get(path) {
      requests.push(path);
      if (path.startsWith('/api/admin/audit-logs?')) {
        if (auditFail) throw Error('审计查询失败');
        return {records: [{id: 71, resourceId: '42', resultStatus: fail ? 'FAILED' : 'SUCCESS'}]};
      }
      return [];
    },
    async post(path) { requests.push(path); if (fail) throw Error('重试失败'); return {successCount: 1}; }
  };
  const Vue = {ref: value => ({value}), reactive: v => v, computed: f => ({get value(){return f();}}), onUnmounted() {}, onMounted: f => f()};
  class BroadcastChannel { postMessage(v){notifications.push(v);} close(){} }
  const window = {AdminApp:{state:{user:{}}}, AdminRouter:{canAccess: (_, name) => allowed && name === 'audit'},
    AdminApi:api, Vue, BroadcastChannel, ElementPlus:{ElMessage:{success(){}, error: s => errors.push(s)},
    ElMessageBox:{confirm: () => cancel ? Promise.reject('cancel') : Promise.resolve()}}};
  vm.runInNewContext(fs.readFileSync('src/main/resources/static/admin/js/pages/push.js','utf8'),{window, Vue, BroadcastChannel, URLSearchParams, setTimeout,clearTimeout});
  return {ui:window.AdminPages.PushPage.setup(), requests, errors, notifications};
}
for (const fail of [false,true]) test(`retry ${fail ? 'failure' : 'success'} refreshes the server audit after POST`, async () => {
  const {ui,requests,notifications} = setup({fail}); await flush(); requests.length=0;
  ui.retryTask({id:42}); await flush();
  assert.equal(requests[0],'/api/admin/push/tasks/42/retry');
  const read = requests.find(x => x.startsWith('/api/admin/audit-logs?'));
  assert.ok(read, 'missing audit query after retry');
  assert.equal(new URLSearchParams(read.split('?')[1]).get('action'),'ADMIN_RETRY_PUSH_TASK');
  assert.equal(ui.retryAudits.value[0].id,71);
  assert.equal(notifications.length,1);
});
test('cancelling does not submit or refresh', async () => {
  const {ui,requests,notifications}=setup({cancel:true}); await flush(); requests.length=0;
  ui.retryTask({id:42}); await flush(); assert.deepEqual(requests,[]); assert.deepEqual(notifications,[]);
});
test('push permission alone never reads audit logs', async () => {
  const {ui,requests}=setup({allowed:false}); ui.retryTask({id:42}); await flush();
  assert.ok(requests.some(x => x.endsWith('/retry'))); assert.ok(!requests.some(x=>x.includes('audit-logs')));
});
test('audit query errors do not replay the retry or report it as failed', async () => {
  const {ui,requests,errors}=setup({auditFail:true}); ui.retryTask({id:42}); await flush();
  assert.equal(requests.filter(x=>x.endsWith('/retry')).length,1); assert.ok(ui.retryAuditError.value); assert.deepEqual(errors,[]);
});
test('audit tab keeps filters and discards stale responses after a retry', async () => {
  const pending=[]; let channel, cleanup, closed=false;
  class BroadcastChannel {
    constructor(name) { assert.equal(name,'studenthub-admin-audit'); channel=this; }
    close(){ closed=true; }
  }
  const Vue = {ref:value=>({value}), reactive:v=>v, computed:f=>({get value(){return f();}}),onMounted:f=>f(),onUnmounted:f=>{cleanup=f;}};
  const window = {Vue,BroadcastChannel,ElementPlus:{},AdminApi:{get:path=>new Promise(resolve=>pending.push({path,resolve}))}};
  vm.runInNewContext(fs.readFileSync('src/main/resources/static/admin/js/pages/audit.js','utf8'), {window, URLSearchParams});
  const ui=window.AdminPages.AuditLogsPage.setup();
  ui.filters.action='ADMIN_RETRY_PUSH_TASK'; ui.pageNum.value=2;
  channel.onmessage({data:'push-retry'});
  const query=new URLSearchParams(pending[1].path.split('?')[1]);
  assert.equal(query.get('pageNum'),'2'); assert.equal(query.get('action'),ui.filters.action);
  pending[1].resolve({records:[{id:72}],total:23}); await flush();
  pending[0].resolve({records:[{id:1}],total:1}); await flush();
  assert.equal(ui.rows.value[0].id,72); assert.equal(ui.total.value,23); cleanup();assert.ok(closed);
});
