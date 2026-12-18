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
