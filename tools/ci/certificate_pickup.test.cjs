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

test('pickup confirmation requires verification, refreshes stale information and sends only once', async () => {
  const calls = [], errors = [];
  const detail = {requestId: '2100000000000000001', version: 2, pickupLocation: '教务大厅',
    pickupTime: '上午', pickupRequirements: '学生证', availableActions: ['CONFIRM_PICKUP', 'PICKUP_READY', 'COMPLETE']};
  const window = {
    AdminApi: {
      async get(path) { return path.includes('?') ? {records: [], total: 0} : {...detail}; },
      async post(path, body) {
        calls.push([path, JSON.parse(JSON.stringify(body))]);
        if (calls.length === 1) {
          Object.assign(detail, {version: 3, pickupRequirements: '校园卡'});
          throw Object.assign(new Error('领取信息已变更'), {status: 409});
        }
      }
    },
    Vue: {ref: value => ({value}), computed: fn => ({get value() {return fn();}})},
    ElementPlus: {ElMessage: {success() {}, warning: assert.fail, error: m => errors.push(m)}}
  };
  vm.runInNewContext(fs.readFileSync('src/main/resources/static/admin/js/pages/requests.js', 'utf8'), {window});
  const page = window.AdminPages.RequestsPage.setup();
  await page.openDetail(detail);
  assert.equal(page.action.value, 'CONFIRM_PICKUP');
  await page.submit();
  assert.equal(calls.length, 0);
  page.verified.value = true;
  await page.submit();
  assert.deepEqual(errors, ['领取信息已变更']);
  assert.equal(page.pickupRequirements.value, '校园卡');
  assert.equal(page.verified.value, false);
  assert.equal(page.detailVisible.value, true);
  page.verified.value = true;
  await Promise.all([page.submit(), page.submit()]);
  const url = '/api/admin/service-requests/2100000000000000001/confirm-pickup';
  assert.deepEqual(calls, [[url, {version: 2}], [url, {version: 3}]]);
  assert.equal(page.detailVisible.value, false);
});
