#!/usr/bin/env python3
"""Deploy the APK verifier through the existing Alibaba Cloud CLI identity; no credential export."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import base64
import sys

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'artifacts/oss-fc-release-20261106'
CLOUD = OUT / 'cloud'
CONFIG = json.loads((CLOUD / 'resources.json').read_text())
FUNCTION = CONFIG['functionName']
REGION = CONFIG['region']
records = json.loads((CLOUD / 'deployment-results.json').read_text()) if (CLOUD / 'deployment-results.json').exists() else []


def call(args, query=None, body=None):
    file_name = None
    try:
        if body is not None:
            fd, file_name = tempfile.mkstemp(prefix='.fc-request-', suffix='.json', dir=OUT)
            with os.fdopen(fd, 'w') as stream:
                json.dump(body, stream)
            args = args + ['--body-file', file_name]
        if args[0] == 'fc':
            args += ['--endpoint', CONFIG['accountId'] + '.' + REGION + '.fc.aliyuncs.com']
        command = ['aliyun'] + args + ['--auto-plugin-install', 'false']
        if query: command += ['--cli-query', query]
        result = subprocess.run(command, text=True, capture_output=True, timeout=180)
        if result.returncode:
            # Request body is never logged; CLI error data is not persisted with secrets.
            print('FAILED:', ' '.join(args[:2]), (result.stderr or result.stdout)[:1200], flush=True)
            raise SystemExit(result.returncode)
        try: data = json.loads(result.stdout)
        except ValueError: data = {'result': 'success'}
        records.append({'operation': args[:2], 'exitStatus': result.returncode, 'result': data})
        (CLOUD / 'deployment-results.json').write_text(json.dumps(records, ensure_ascii=False, indent=2))
        print('CLOUD PASS:', ' '.join(args[:2]), flush=True)
        return data
    finally:
        if file_name: Path(file_name).unlink(missing_ok=True)


identity = call(['sts', 'GetCallerIdentity'], '{AccountId:AccountId,Arn:Arn}')
assert identity['AccountId'] == CONFIG['accountId'], 'Current account changed'
for role, trust in ([] if '--resume-function' in sys.argv else [('student-hub-apk-verifier', 'student-hub-apk-verifier-trust.json'),
                    ('student-hub-apk-oss-trigger', 'student-hub-apk-oss-trigger-trust.json')]):
    call(['ram', 'CreateRole', '--RoleName', role, '--AssumeRolePolicyDocument', (CLOUD / trust).read_text()], 'Role.{name:RoleName,arn:Arn}')
for policy, filename, role in ([] if '--resume-function' in sys.argv else [('StudentHubApkVerifierRead', 'read-policy.json', 'student-hub-apk-verifier'),
                               ('StudentHubApkOssInvoke', 'invoke-policy.json', 'student-hub-apk-oss-trigger')]):
    call(['ram', 'CreatePolicy', '--PolicyName', policy, '--PolicyDocument', (CLOUD / filename).read_text()], 'Policy.{name:PolicyName,type:PolicyType}')
    call(['ram', 'AttachPolicyToRole', '--PolicyType', 'Custom', '--PolicyName', policy, '--RoleName', role])

call(['oss', 'cors', '--method', 'put', 'oss://' + CONFIG['bucket'], str(CLOUD / 'cors.xml'),
      '--region', REGION, '--endpoint', 'https://oss-cn-chengdu.aliyuncs.com'])
call(['oss', 'cp', str(ROOT / 'deploy/fc/apk-verifier/target/apk-verifier-1.0.0.jar'),
      'oss://' + CONFIG['bucket'] + '/' + CONFIG['codeObject'], '--region', REGION,
      '--endpoint', 'https://oss-cn-chengdu.aliyuncs.com'])
secret = os.environ.get('APP_RELEASE_CALLBACK_SECRET') or (OUT / '.callback-secret').read_text().strip()
assert len(secret) >= 32, 'Callback secret must have at least 32 characters'
function = dict(functionName=FUNCTION, description='Student Hub APK verification from OSS internal endpoint', runtime='java11',
                handler='com.studenthub.release.ApkVerifierFunction::handleRequest',
                role='acs:ram::' + CONFIG['accountId'] + ':role/student-hub-apk-verifier',
                timeout=300, memorySize=1024, cpu=1, diskSize=512, instanceConcurrency=1, internetAccess=True,
                code=dict(zipFile=base64.b64encode((ROOT / 'deploy/fc/apk-verifier/target/apk-verifier-1.0.0.jar').read_bytes()).decode()),
                environmentVariables=dict(OSS_BUCKET=CONFIG['bucket'], OSS_INTERNAL_ENDPOINT='https://oss-cn-chengdu-internal.aliyuncs.com',
                    CALLBACK_URL='https://mycc.sailtrack.cn/api/public/app-version/uploads/callback', CALLBACK_SECRET=secret))
if '--resume-function' in sys.argv:
    function.pop('functionName')
    call(['fc', 'UpdateFunction', '--functionName', FUNCTION, '--region', REGION], '{name:functionName,runtime:runtime}', function)
else:
    call(['fc', 'CreateFunction', '--region', REGION], '{name:functionName,runtime:runtime,state:state,lastUpdateStatus:lastUpdateStatus}', function)
call(['fc', 'PutConcurrencyConfig', '--functionName', FUNCTION, '--region', REGION], body={'reservedConcurrency': 2})
call(['fc', 'PutAsyncInvokeConfig', '--functionName', FUNCTION, '--region', REGION], body={
    'asyncTask': True, 'maxAsyncEventAgeInSeconds': 1800, 'maxAsyncRetryAttempts': 2})
trigger = dict(triggerName='student-hub-apk-upload-complete', triggerType='oss',
               sourceArn='acs:oss:' + REGION + ':' + CONFIG['accountId'] + ':' + CONFIG['bucket'],
               invocationRole='acs:ram::' + CONFIG['accountId'] + ':role/student-hub-apk-oss-trigger',
               triggerConfig=json.dumps({'events': ['oss:ObjectCreated:PutObject', 'oss:ObjectCreated:CompleteMultipartUpload'],
                   'filter': {'key': {'prefix': CONFIG['prefix'], 'suffix': '.apk'}}}))
if '--resume-function' in sys.argv:
    update = {key: trigger[key] for key in ('invocationRole', 'triggerConfig')}
    call(['fc', 'UpdateTrigger', '--functionName', FUNCTION, '--triggerName', trigger['triggerName'], '--region', REGION], '{name:triggerName,type:triggerType}', update)
else:
    call(['fc', 'CreateTrigger', '--functionName', FUNCTION, '--region', REGION], '{name:triggerName,type:triggerType,source:sourceArn}', trigger)
print('CLOUD READY: browser OSS multipart + same-region FC verifier + authenticated JSON callback', flush=True)
