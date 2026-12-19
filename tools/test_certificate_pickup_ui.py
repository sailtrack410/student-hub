"""Exercise the real admin request component and HTTP client with a local API fixture."""
import os
from pathlib import Path
from urllib.parse import urlsplit

from playwright.sync_api import expect, sync_playwright

BASE = os.environ['WEB_SMOKE_URL']
OUT = Path(os.environ['WEB_SMOKE_OUT'])
HARNESS = '''<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
<link rel="stylesheet" href="/admin/vendor/element-plus.css">
<link rel="stylesheet" href="/admin/css/admin.css"><link rel="stylesheet" href="/admin/css/pages.css">
<link rel="stylesheet" href="/admin/css/campus-os.css"><link rel="stylesheet" href="/admin/css/design-system.css">
</head><body><div id="app" style="padding:24px;height:100vh"></div>
<script src="/admin/vendor/vue.global.prod.js"></script><script src="/admin/vendor/element-plus.full.min.js"></script>
<script src="/admin/js/pages/requests.js"></script><script type="module">
import '/admin/js/core/api.js'; Vue.createApp(AdminPages.RequestsPage).use(ElementPlus).mount('#app');
</script></body></html>'''
REQUESTS = '/api/admin/service-requests'
RECORD = REQUESTS + '/2100000000000000001'
notice = dict(pickupLocation='教务大厅', pickupTime='工作日上午', pickupRequirements='学生证')
detail = dict(requestId=RECORD.split('/')[-1], requestNo='SR-10001', itemName='在读证明', title='实习求职',
              status='PROCESSING', flowType='MANUAL', itemCode='CERT-ENROLL', version=1, formData={'copies': 2},
              formSchema=[dict(key='copies', label='份数', type='number')], requester=dict(displayName='测试学生'),
              submittedAt='2026-12-17T14:00:00', availableActions=['PICKUP_READY', 'COMPLETE', 'REJECT'])
posts = []


def api(route):
    request = route.request
    path = urlsplit(request.url).path
    if request.method == 'GET':
        assert path in (REQUESTS, RECORD)
        data = dict(records=[detail], total=1) if path == REQUESTS else detail
    else:
        assert request.method == 'POST'
        posts.append((path, request.post_data_json))
        data = None
        if path == RECORD + '/pickup':
            detail.update(notice, statusLabel='待领取', businessStatus='READY_FOR_PICKUP', version=2,
                          availableActions=['CONFIRM_PICKUP', 'PICKUP_READY', 'COMPLETE', 'REJECT'])
        else:
            assert path == RECORD + '/confirm-pickup'
            detail.update(status='COMPLETED', statusLabel='已领取', businessStatus='PICKED_UP',
                          pickedUpAt='2026-12-18T10:15:00', completedAt='2026-12-18T10:15:00', availableActions=[],
                          timeline=[dict(action='CONFIRM_PICKUP', operatorName='教务老师', createdAt='2026-12-18T10:15:00')])
    route.fulfill(json=dict(success=True, data=data))


with sync_playwright() as playwright:
    OUT.mkdir(parents=True, exist_ok=True)
    browser = playwright.chromium.launch(headless=True, channel=os.getenv('WEB_SMOKE_CHANNEL'))
    page = browser.new_page(viewport={'width': 1440, 'height': 1000})
    errors = []
    page.on('pageerror', lambda error: errors.append(str(error)))
    page.route('**/__certificate_test', lambda route: route.fulfill(content_type='text/html', body=HARNESS))
    page.route('**/api/admin/service-requests**', api)
    try:
        page.goto(BASE + '/__certificate_test')
        page.get_by_text('办理', exact=True).click()
        send = page.get_by_role('button', name='发送领取通知')
        send.click()
        expect(page.get_by_text('请填写领取地点和领取时间', exact=True)).to_be_visible()
        assert not posts
        for key, value in notice.items():
            page.locator('#' + key).fill(value)
        send.click()
        expect(page.locator('tbody')).to_contain_text('待领取')
        assert posts == [(RECORD + '/pickup', notice)]
        page.get_by_text('办理', exact=True).click()
        confirm = page.get_by_role('button', name='确认已领取')
        expect(confirm).to_be_disabled()
        page.get_by_text('更新领取通知', exact=True).click()
        expect(page.get_by_label('所需证件')).to_have_value('学生证')
        page.get_by_text('核验领取', exact=True).click()
        page.get_by_role('checkbox', name='已核对领取人并交付本单证明').check()
        page.locator('.pcard').screenshot(path=OUT / 'verification.png')
        confirm.click()
        expect(page.locator('tbody')).to_contain_text('已领取')
        assert posts[1:] == [(RECORD + '/confirm-pickup', {'version': 2})]
        expect(page.get_by_text('办理', exact=True)).to_have_count(0)
        page.get_by_text('详情', exact=True).click()
        card = page.locator('.pcard')
        expect(card).to_contain_text('实际领取时间　2026-12-18 10:15')
        expect(card).to_contain_text('教务老师')
        expect(confirm).to_have_count(0)
        card.screenshot(path=OUT / 'receipt.png')
        assert not errors, errors
        print('PASS certificate notice, verification, receipt and history')
    finally:
        page.screenshot(path=OUT / 'certificate.png')
        browser.close()
