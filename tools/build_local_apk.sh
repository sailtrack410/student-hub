#!/bin/sh
set -eu
LOCAL_PROJECT_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
LOCAL_API_BASE=${LOCAL_API_BASE:-http://127.0.0.1:9000}
LOCAL_APK_OUTPUT=${LOCAL_APK_OUTPUT:-$LOCAL_PROJECT_ROOT/artifacts/local-p0-20261106/StudentHub-1.2.2-local.apk}
cd "$LOCAL_PROJECT_ROOT/app"
STUDENTHUB_LOCAL_TEST=true flutter build apk --no-pub --release \
  --target-platform=android-arm64 --dart-define="API_BASE=$LOCAL_API_BASE" \
  --dart-define=LOCAL_TEST=true
mkdir -p "$(dirname -- "$LOCAL_APK_OUTPUT")"
cp build/app/outputs/flutter-apk/app-release.apk "$LOCAL_APK_OUTPUT"
echo "LOCAL APK: $LOCAL_APK_OUTPUT"
echo "API_BASE: $LOCAL_API_BASE"
echo 'PACKAGE: com.studenthub.app.local'
