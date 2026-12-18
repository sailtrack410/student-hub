const test = require('node:test');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const fs = require('node:fs');
const flush = () => new Promise(resolve => setImmediate(resolve));

test('admin pickup uses the current application, validates both fields, and prevents duplicate sends', async () => {
  const calls = [], warnings = [];
  const detail = {requestId: '103', availableActions: ['PICKUP_READY', 'COMPLETE', 'REJECT']};
  const window = {
    AdminApi: {
      async get(path) { return path.includes('?') ? {records: [], total: 0} : detail; },
      async post(path, body) { calls.push([path, JSON.parse(JSON.stringify(body))]); }
    },
    Vue: {ref: value => ({value}), computed: fn => ({get value() {return fn();}})},
    ElementPlus: {ElMessage: {success() {}, warning: m => warnings.push(m), error: assert.fail}}
  };
  vm.runInNewContext(fs.readFileSync('src/main/resources/static/admin/js/pages/requests.js','utf8'), {window});
  const page = window.AdminPages.RequestsPage.setup();
  page.openDetail(detail);
  await flush();
  assert.equal(page.action.value, 'PICKUP_READY');
  page.pickupLocation.value = ' 教务大厅 ';
  page.pickupTime.value = '  ';
  await page.submit();
  assert.equal(warnings.length, 1);
  assert.equal(calls.length, 0);
  page.pickupTime.value = '上午';
  await Promise.all([page.submit(), page.submit()]);
  assert.deepEqual(calls, [['/api/admin/service-requests/103/pickup', {pickupLocation:'教务大厅', pickupTime:'上午'}]]);
  Object.assign(detail, calls[0][1]);
  page.openDetail(detail);
  await flush();
  assert.equal(page.action.value, 'COMPLETE');
  page.action.value = 'PICKUP_READY';
  await page.submit();
  assert.equal(calls.length, 1);
  page.action.value = 'COMPLETE';
  await page.submit();
  assert.deepEqual(calls[1], ['/api/admin/service-requests/103/complete', {comment:null}]);
});
