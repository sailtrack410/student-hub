#!/usr/bin/env python3
"""开发机 APK 推包：OSS 直传 → 云端签名校验 → 草稿 → 可选发布 → 公开下载校验。

只依赖 Python 3 标准库。默认仅保存草稿；--publish 才会切换当前发布版本。
"""
import argparse
import hashlib
import http.client
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from urllib.parse import quote, urlsplit, urljoin

ROOT = Path(__file__).resolve().parents[1]
MAX_PACKAGE = 300 * 1024 * 1024


class PublishError(Exception):
    pass


class Api:
    def __init__(self, base_url, token):
        self.base = urlsplit(base_url)
        if self.base.scheme not in ('http', 'https') or not self.base.hostname or self.base.username or self.base.query or self.base.fragment:
            raise PublishError('--base-url 需为无账号、查询参数的 HTTP(S) 服务地址')
        self.token = token

    def connection(self):
        cls = http.client.HTTPSConnection if self.base.scheme == 'https' else http.client.HTTPConnection
        return cls(self.base.hostname, self.base.port, timeout=180)

    def path(self, path):
        return self.base.path.rstrip('/') + path

    def call(self, method, path, data=None, file=None):
        headers = {'Accept': 'application/json', 'Authorization': 'Bearer ' + self.token}
        body = None
        if file:
            headers['Content-Type'] = 'application/octet-stream'
            headers['Content-Length'] = str(file.stat().st_size)
        elif data is not None:
            body = json.dumps(data, ensure_ascii=False).encode()
            headers['Content-Type'] = 'application/json'
        conn = self.connection()
        try:
            if file:
                with file.open('rb') as stream:
                    conn.request(method, self.path(path), body=stream, headers=headers)
            else:
                conn.request(method, self.path(path), body=body, headers=headers)
            response = conn.getresponse()
            raw = response.read(2 * 1024 * 1024)
            try:
                payload = json.loads(raw)
            except (ValueError, UnicodeError):
                raise PublishError(f'{method} {path.split("?")[0]} 返回非 JSON（HTTP {response.status}）') from None
            if response.status >= 300 or payload.get('success') is not True:
                raise PublishError(f'{method} {path.split("?")[0]} 失败（HTTP {response.status}）：{payload.get("message", "请求失败")}')
            return payload.get('data')
        finally:
            conn.close()

    def verify_download(self, version_id, expected_sha, expected_size):
        target = self.base._replace(path=self.path('/api/public/app-version/' + str(version_id) + '/package'), query='').geturl()
        for hop in range(6):
            address = urlsplit(target)
            if address.scheme not in ('http', 'https') or address.username or not address.hostname:
                raise PublishError('公开下载地址无效')
            if self.base.scheme == 'https' and address.scheme != 'https':
                raise PublishError('公开下载地址需要 HTTPS')
            cls = http.client.HTTPSConnection if address.scheme == 'https' else http.client.HTTPConnection
            conn = cls(address.hostname, address.port, timeout=180)
            try:
                conn.request('GET', address.path + ('?' + address.query if address.query else ''))
                response = conn.getresponse()
                if response.status in (301, 302, 303, 307, 308):
                    target = urljoin(target, response.getheader('Location') or '')
                    continue
                if response.status != 200:
                    raise PublishError(f'公开下载校验失败（HTTP {response.status}）')
                digest, received = hashlib.sha256(), 0
                while chunk := response.read(64 * 1024):
                    received += len(chunk)
                    if received > expected_size:
                        raise PublishError('公开下载大小超过本地安装包')
                    digest.update(chunk)
                if received != expected_size or digest.hexdigest() != expected_sha:
                    raise PublishError('公开下载大小或 SHA-256 与本地安装包不一致')
                return
            finally:
                conn.close()
        raise PublishError('公开下载跳转次数过多')


def direct_upload(api, apk, channel, digest):
    # 已上传的相同文件可重用；其余文件由 FC 解析后选择相应草稿。
    rows = api.call('GET', '/api/admin/app-versions?platform=ANDROID')
    same = [row for row in rows if row['channel'] == channel and row.get('packageSha256') == digest and row.get('packageMetadata')]
    if same:
        return same[0]
    task = api.call('POST', '/api/admin/app-versions/uploads', dict(fileName=apk.name, fileSize=apk.stat().st_size, channel=channel))
    print('OSS 上传任务：' + task['id'], flush=True)
    def part_upload(part):
        offset = (part['number'] - 1) * int(task['partSize'])
        with apk.open('rb') as stream:
            stream.seek(offset)
            content = stream.read(int(task['partSize']))
        address = urlsplit(part['url'])
        if address.scheme != 'https' or not address.hostname or address.username:
            raise PublishError('OSS 上传地址需要 HTTPS')
        for attempt in range(3):
            conn = http.client.HTTPSConnection(address.hostname, address.port, timeout=300)
            try:
                conn.request('PUT', address.path + '?' + address.query, content, {'Content-Type': 'application/octet-stream'})
                response = conn.getresponse()
                response.read(4096)
                if 200 <= response.status < 300:
                    return
                if attempt == 2:
                    raise PublishError(f'OSS 分片上传失败（HTTP {response.status}）')
            except (OSError, http.client.HTTPException):
                if attempt == 2:
                    raise PublishError('OSS 分片上传连接失败') from None
            finally:
                conn.close()
            time.sleep(attempt + 1)
    try:
        with ThreadPoolExecutor(max_workers=3) as executor:
            list(executor.map(part_upload, task['parts']))
    except Exception:
        try: api.call('DELETE', '/api/admin/app-versions/uploads/' + task['id'])
        except Exception: pass
        raise
    task = api.call('POST', '/api/admin/app-versions/uploads/' + task['id'] + '/complete')
    print('OSS 上传完成，正在等待云端签名校验', flush=True)
    end = time.monotonic() + 1200
    while time.monotonic() < end:
        if task['status'] == 'READY':
            return task['version']
        if task['status'] in ('FAILED', 'CANCELLED'):
            raise PublishError(task.get('errorMessage') or '云端安装包校验失败')
        time.sleep(2)
        task = api.call('GET', '/api/admin/app-versions/uploads/' + task['id'])
    raise PublishError('云端校验仍在处理中，请在管理端查看任务 ' + task['id'])


def sha256(path):
    digest = hashlib.sha256()
    with path.open('rb') as stream:
        while chunk := stream.read(64 * 1024):
            digest.update(chunk)
    return digest.hexdigest()


def arguments(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--base-url', required=True, help='目标后端，例如 https://mycc.sailtrack.cn')
    parser.add_argument('--apk', type=Path, default=ROOT / 'app/build/app/outputs/flutter-apk/app-release.apk')
    parser.add_argument('--notes-file', type=Path, required=True, help='UTF-8 纯文本更新日志，最多 4000 字')
    parser.add_argument('--channel', default='OFFICIAL')
    parser.add_argument('--min-version', type=int, default=0)
    parser.add_argument('--force-update', action='store_true')
    parser.add_argument('--publish', action='store_true', help='上传并发布；默认仅保存草稿')
    parser.add_argument('--build', action='store_true', help='先使用 Flutter 构建正式签名 release APK')
    parser.add_argument('--api-base', help='构建时的 API_BASE，默认与 --base-url 相同')
    return parser.parse_args(argv)


def run(args):
    token = os.environ.get('STUDENTHUB_ADMIN_TOKEN', '').strip()
    if not token:
        raise PublishError('请通过 STUDENTHUB_ADMIN_TOKEN 环境变量设置管理端登录令牌')
    api = Api(args.base_url, token)
    channel = args.channel.strip().upper()
    if not re.fullmatch(r'[A-Z0-9_-]{1,32}', channel):
        raise PublishError('渠道需为 1 至 32 位字母、数字、下划线或连字符')
    notes = args.notes_file.read_text(encoding='utf-8').strip()
    if not notes or len(notes) > 4000:
        raise PublishError('更新日志需为 1 至 4000 字的 UTF-8 纯文本')
    if args.min_version < 0:
        raise PublishError('--min-version 需为非负整数')
    if args.build:
        if not (ROOT / 'app/android/key.properties').is_file():
            raise PublishError('正式构建需要 app/android/key.properties 和对应签名文件')
        default_apk = ROOT / 'app/build/app/outputs/flutter-apk/app-release.apk'
        if args.apk.resolve() != default_apk.resolve():
            raise PublishError('--build 使用默认产物路径，请去掉 --apk；上传已有包时去掉 --build')
        subprocess.run(['flutter', 'build', 'apk', '--release', '--dart-define=API_BASE=' + (args.api_base or args.base_url)],
                       cwd=ROOT / 'app', check=True)
    apk = args.apk.resolve()
    if apk.suffix.lower() != '.apk' or not apk.is_file() or not 0 < apk.stat().st_size <= MAX_PACKAGE:
        raise PublishError('--apk 需指向不超过 300MB 的 APK 文件')
    size, digest = apk.stat().st_size, sha256(apk)
    direct = api.call('GET', '/api/admin/app-versions/upload-settings')['enabled']
    if direct:
        version = direct_upload(api, apk, channel, digest)
        metadata = version['packageMetadata']
        version_id = version['id']
        if args.min_version > metadata['versionCode']:
            raise PublishError('--min-version 不能大于 APK 的 versionCode')
        if version['status'] != 'DRAFT' and not args.publish:
            raise PublishError('该版本已发布或已下线；发布模式可复用相同安装包，草稿模式需使用新构建号')
        api.call('POST', '/api/admin/app-versions/' + str(version_id) + '/metadata',
                 dict(updateLog=notes, forceUpdate=args.force_update, minSupportedVersionCode=args.min_version))
        print('APK：' + metadata['packageName'] + ' / ' + metadata['versionName'] + ' / code ' + str(metadata['versionCode']), flush=True)
    else:
        suffix = '?fileName=' + quote(apk.name, safe='')
        metadata = api.call('POST', '/api/admin/app-versions/package-inspection' + suffix, file=apk)
        print('APK：' + metadata['packageName'] + ' / ' + metadata['versionName'] + ' / code ' + str(metadata['versionCode']), flush=True)
        if args.min_version > metadata['versionCode']:
            raise PublishError('--min-version 不能大于 APK 的 versionCode')
        payload = dict(platform='ANDROID', channel=channel, versionCode=metadata['versionCode'],
                       versionName=metadata['versionName'], minSupportedVersionCode=args.min_version,
                       forceUpdate=args.force_update, updateLog=notes, downloadUrl=None)
        rows = api.call('GET', '/api/admin/app-versions?platform=ANDROID')
        matches = [row for row in rows if row['channel'] == channel and row['versionCode'] == metadata['versionCode']]
        if matches:
            version = matches[0]
            if version['versionName'] != metadata['versionName']:
                raise PublishError('已有版本的名称与 APK 不一致，请在管理端处理版本冲突')
            if version['status'] != 'DRAFT' and version.get('packageSha256') != digest:
                raise PublishError('相同版本号已经发布过不同安装包，请增加 versionCode 后推包')
            if version['status'] != 'DRAFT' and not args.publish:
                raise PublishError('该版本已发布或已下线；发布模式可复用相同安装包，草稿模式需使用新构建号')
        else:
            version = api.call('POST', '/api/admin/app-versions', payload)
        version_id = version['id']
        print('版本 ID：' + str(version_id) + '（失败后可用相同命令继续）', flush=True)
        if version['status'] == 'DRAFT':
            api.call('PUT', '/api/admin/app-versions/' + str(version_id), payload)
            version = api.call('POST', '/api/admin/app-versions/' + str(version_id) + '/package' + suffix, file=apk)
    # 后端为避免 JS 精度丢失，将 Long（包括包大小和 ID）序列化为字符串。
    if version.get('packageSha256') != digest or int(version.get('packageSize') or 0) != size or version.get('packageMetadata') != metadata:
        raise PublishError('服务器安装包信息与本地不一致，发布步骤已停止')
    if args.publish:
        api.call('POST', '/api/admin/app-versions/' + str(version_id) + '/metadata',
                 dict(updateLog=notes, forceUpdate=args.force_update, minSupportedVersionCode=args.min_version))
        api.call('POST', '/api/admin/app-versions/' + str(version_id) + '/publish')
        latest = api.call('GET', '/api/public/app-version/latest?platform=ANDROID&channel=' + quote(channel) + '&versionCode=0')
        if not latest.get('latest') or str(latest['latest']['id']) != str(version_id) or latest['latest'].get('packageSha256') != digest:
            raise PublishError('当前发布版本与目标不一致，请检查是否有其他发布操作')
        api.verify_download(version_id, digest, size)
        print('PUBLISHED：发布成功，公开下载大小和 SHA-256 校验通过', flush=True)
    else:
        print('DRAFT：安装包与更新日志已保存，尚未发布', flush=True)
    print('SHA-256：' + digest, flush=True)
    return 0


def main(argv=None):
    try:
        return run(arguments(argv))
    except (PublishError, OSError, ValueError, KeyError, TypeError, http.client.HTTPException, subprocess.CalledProcessError) as error:
        print('推包失败：' + str(error), file=sys.stderr)
        return 1


if __name__ == '__main__':
    sys.exit(main())
