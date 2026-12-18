# APK 测试夹具

这些 8.5KB 的 APK 为本地生成的独立测试样本，包名 `com.studenthub.fixture`，没有 DEX、网络权限或业务代码。
使用 Android Build Tools 36.0.0 的 `aapt package` 编译最小 Manifest，再以 `apksigner sign` 签名；两个临时 RSA 2048 证书由 `keytool` 生成，私钥已随临时目录删除，与应用正式签名无关。

| 文件 | versionCode / versionName | 内容 / 证书 |
|---|---|---|
| v1.apk | 1 / 1.1 | fixture.txt=old / one |
| v1-repacked.apk | 1 / 1.1 | fixture.txt=new / one |
| v2.apk | 2 / 1.2 | fixture.txt=next / one |
| v5.apk | 5 / 1.5.0 | fixture.txt=release / one |
| v2-other-signer.apk | 2 / 1.2 | fixture.txt=next / two |

Manifest 包含 `uses-sdk minSdkVersion=24 targetSdkVersion=35` 和 `application hasCode=false`。测试通过固定二进制样本运行，不要求 CI 安装 Android SDK。涵盖 Manifest 解析、真实签名验证、篡改拒绝及不同证书的覆盖安装保护。
