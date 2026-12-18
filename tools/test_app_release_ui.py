#!/usr/bin/env python3
"""版本页浏览器回归；静态服务器提供真实页面脚本，API 使用明确的测试夹具。

WEB_SMOKE_URL 默认 http://127.0.0.1:9127；不连接生产接口。
"""
import copy
import json
import os
from pathlib import Path
from urllib.parse import urlsplit
from playwright.sync_api import sync_playwright, expect

ROOT = Path(__file__).resolve().parents[1]
BASE = os.environ.get('WEB_SMOKE_URL', 'http://127.0.0.1:9127')
OUT = Path(os.environ.get('WEB_SMOKE_OUT', str(ROOT / 'artifacts/release-p0-20261105/ui')))
OUT.mkdir(parents=True, exist_ok=True)
META = dict(packageName='com.studenthub.fixture', versionCode=1, versionName='1.1', signerSha256='a' * 64)
rows = [dict(id=str(2100000000000000000 + code), platform='ANDROID', channel='UI_TEST', versionCode=code,
             versionName='1.' + str(code), minSupportedVersionCode=0, forceUpdate=False, updateLog='测试说明',
             hasPackage=True, packageFileName='fixture.apk', packageSize=8540, packageSha256='b' * 64,
             packageMetadata=dict(META, versionCode=code, versionName='1.' + str(code)),
             status=status, downloadUrl='/api/public/app-version/fixture/package', downloadCount=0)
        for code, status in [(2, 'PUBLISHED'), (1, 'OFFLINE')]]
calls = []
fail_next_upload = False
tasks = {}
oss_puts = []
HARNESS = '''<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
<link rel="stylesheet" href="/admin/vendor/element-plus.css">
<link rel="stylesheet" href="/admin/css/admin.css"><link rel="stylesheet" href="/admin/css/pages.css">
<link rel="stylesheet" href="/admin/css/campus-os.css"><link rel="stylesheet" href="/admin/css/design-system.css">
</head><body><div id="app" style="padding:24px;height:100vh"></div>
<script src="/admin/vendor/vue.global.prod.js"></script><script src="/admin/vendor/element-plus.full.min.js"></script>
<script src="/admin/js/pages/versions.js"></script><script type="module">
import '/admin/js/core/api.js'; Vue.createApp(AdminPages.AppVersionsPage).use(ElementPlus).mount('#app');
</script></body></html>'''


def api(route):
    global fail_next_upload
    request = route.request
    path = urlsplit(request.url).path
    calls.append((request.method, path))
    data = None
    if path.endswith('/upload-settings'):
        data = dict(enabled=True)
    elif path == '/api/admin/app-versions/uploads':
        task_id = '00000000-0000-4000-8000-' + str(len(tasks) + 1).zfill(12)
        data = dict(id=task_id, status='UPLOADING', fileName='v1.apk', fileSize=8540, partSize=8*1024*1024,
                    parts=[dict(number=1, url='https://fixture-bucket.oss-cn-chengdu.aliyuncs.com/package?task=' + task_id)],
                    failure=fail_next_upload, polls=0)
        fail_next_upload = False
        tasks[task_id] = data
    elif '/uploads/' in path:
        task_id = path.split('/')[5]
        data = tasks[task_id]
        if request.method == 'DELETE':
            data['status'] = 'CANCELLED'
        elif path.endswith('/complete'):
            assert any(task_id in url for url in oss_puts)
            data['status'] = 'VERIFYING'
        elif request.method == 'GET' and data['status'] == 'VERIFYING':
            data['polls'] += 1
            if data['polls'] >= 2:
                if data['failure']:
                    data.update(status='FAILED', errorMessage='存储暂不可用')
                else:
                    version = next((r for r in rows if r['id'] == '2100000000000000003'), None)
                    if not version:
                        version = dict(id='2100000000000000003', platform='ANDROID', channel='OFFICIAL', versionCode=1,
                            versionName='1.1', minSupportedVersionCode=0, forceUpdate=False, updateLog='',
                            hasPackage=True, packageFileName='v1.apk', packageSize=8540, packageMetadata=copy.deepcopy(META), status='DRAFT')
                        rows.append(version)
                    data.update(status='READY', version=version)
    elif request.method == 'GET':
        data = rows
    elif path.endswith('/package-inspection'):
        assert request.post_data_buffer == (ROOT / 'src/test/resources/apk/v1.apk').read_bytes()
        data = META
    elif path == '/api/admin/app-versions':
        data = dict(request.post_data_json, id='2100000000000000003', status='DRAFT', hasPackage=False)
        rows.append(data)
    else:
        version = next(r for r in rows if r['id'] == path.split('/')[4])
        if path.endswith('/metadata'):
            body = request.post_data_json
            assert set(body) == {'updateLog', 'forceUpdate', 'minSupportedVersionCode'}
            version.update(body)
        elif path.endswith('/package'):
            version.update(hasPackage=True, packageMetadata=copy.deepcopy(META))
        elif path.endswith('/publish'):
            for row in rows:
                if row['status'] == 'PUBLISHED': row['status'] = 'OFFLINE'
            version['status'] = 'PUBLISHED'
        elif request.method == 'PUT':
            version.update(request.post_data_json)
        data = version
    route.fulfill(status=200, content_type='application/json', body=json.dumps(dict(success=True, data=data)))


with sync_playwright() as playwright:
    browser = playwright.chromium.launch(headless=True, **({'channel': 'chrome'} if Path('/Applications/Google Chrome.app').exists() else {}))
    page = browser.new_page(viewport={'width': 1440, 'height': 1000})
    errors = []
    page.on('pageerror', lambda error: errors.append(str(error)))
    page.route('**/__release_p0_test', lambda route: route.fulfill(content_type='text/html', body=HARNESS))
    page.route('**/api/admin/app-versions**', api)
    def oss(route):
        request = route.request
        headers = {'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Methods': 'PUT,OPTIONS', 'Access-Control-Allow-Headers': '*'}
        if request.method == 'OPTIONS':
            route.fulfill(status=200, headers=headers)
            return
        assert request.method == 'PUT' and request.resource_type == 'xhr'
        assert 'authorization' not in request.headers
        oss_puts.append(request.url)
        route.fulfill(status=200, headers=headers)
    page.route('https://fixture-bucket.oss-cn-chengdu.aliyuncs.com/**', oss)
    page.goto(BASE + '/__release_p0_test')
    page.wait_for_load_state('networkidle')
    expect(page.get_by_text('恢复发布', exact=True)).to_be_visible()
    page.screenshot(path=str(OUT / 'versions.png'), full_page=True)
    page.get_by_text('说明与策略', exact=True).first.click()
    expect(page.get_by_text('编辑说明与更新策略', exact=True)).to_be_visible()
    expect(page.locator('.pcard input[type="number"]:visible')).to_have_count(1)
    expect(page.locator('.pcard select:visible')).to_have_count(0)
    page.locator('.pcard textarea').fill('浏览器验证：修正已发布版本说明')
    page.locator('.pcard .switch').click()
    page.locator('.pcard input[type="number"]').fill('1')
    page.screenshot(path=str(OUT / 'metadata.png'), full_page=True)
    page.get_by_role('button', name='保存', exact=True).click()
    expect(page.locator('.pmask')).not_to_have_class('pmask show')
    assert rows[0]['updateLog'] == '浏览器验证：修正已发布版本说明'
    assert rows[0]['forceUpdate'] is True
    assert rows[0]['status'] == 'PUBLISHED'
    print('UI PASS: published metadata changes without changing identity or package')

    page.get_by_text('恢复发布', exact=True).click()
    expect(page.locator('.el-message-box')).to_contain_text('不会自动降级')
    page.locator('.el-message-box').get_by_role('button', name='恢复发布', exact=True).click()
    expect(page.get_by_text('已发布', exact=True)).to_have_count(2)  # filter option and current row
    page.wait_for_function("document.querySelector('tbody').textContent.includes('已发布')")
    assert rows[1]['status'] == 'PUBLISHED' and rows[0]['status'] == 'OFFLINE'
    print('UI PASS: restore action confirms and switches published version')

    page.locator('#app-version-inspect').set_input_files(str(ROOT / 'src/test/resources/apk/v1.apk'))
    expect(page.get_by_role('status')).to_contain_text('云端签名校验中')
    expect(page.locator('.pmask')).not_to_have_class('pmask show')
    expect(page.locator('.pcard input[type="number"]').first).to_have_value('1', timeout=15000)
    expect(page.locator('.pcard input[placeholder="如 1.2.0"]')).to_have_value('1.1')
    expect(page.locator('.pcard')).to_contain_text('com.studenthub.fixture')
    assert rows[-1]['hasPackage'] and rows[-1]['id'] == '2100000000000000003', 'APK must already be saved before metadata form opens'
    before_save = len(calls)
    page.locator('.pcard textarea').fill('从真实测试 APK 创建草稿')
    page.get_by_role('button', name='保存', exact=True).click()
    expect(page.locator('.pmask')).not_to_have_class('pmask show')
    assert rows[-1]['status'] == 'DRAFT' and rows[-1]['hasPackage']
    assert calls[before_save:][0] == ('PUT', '/api/admin/app-versions/2100000000000000003')
    assert not any(path.endswith('/package') or path.endswith('/package-inspection') for _, path in calls), 'Metadata save must not reupload the APK'
    assert sum(path == '/api/admin/app-versions/uploads' and method == 'POST' for method, path in calls) == 1
    assert not any(path.endswith('/from-apk') for _, path in calls)
    assert len(oss_puts) == 1
    assert not any(path.endswith('/2100000000000000003/publish') for _, path in calls)
    assert not errors, errors
    print('UI PASS: binary goes directly to OSS; cloud verification precedes editor; metadata saves JSON only')
    page.reload(wait_until='networkidle')
    expect(page.locator('tbody tr').filter(has_text='OFFICIAL')).to_contain_text('v1.apk')
    print('UI PASS: refreshing retains the uploaded draft')
    pending = next(iter(tasks.values()))
    pending.update(status='VERIFYING', polls=0)
    page.evaluate("id => sessionStorage.setItem('studenthub_app_package_upload', id)", pending['id'])
    page.reload(wait_until='networkidle')
    expect(page.locator('.pcard input[placeholder="如 1.2.0"]')).to_have_value('1.1', timeout=15000)
    page.locator('.pcard .x').click()
    assert len(oss_puts) == 1
    print('UI PASS: refresh resumes cloud verification without retransmitting APK')
    fail_next_upload = True
    original_count = len(rows)
    page.locator('#app-version-inspect').set_input_files(str(ROOT / 'src/test/resources/apk/v1.apk'))
    expect(page.get_by_text('存储暂不可用', exact=True)).to_be_visible(timeout=15000)
    expect(page.locator('.pmask')).not_to_have_class('pmask show')
    assert len(rows) == original_count
    expect(page.get_by_role('button', name='从 APK 新建', exact=True)).to_be_enabled()
    assert not errors, errors
    page.screenshot(path=str(OUT / 'single-upload.png'), full_page=True)
    print('UI PASS: failed upload leaves no empty draft or editor; action recovers')
    browser.close()
