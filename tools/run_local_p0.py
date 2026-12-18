#!/usr/bin/env python3
"""Start the packaged local backend with isolated H2 data and the configured real AI provider."""
from pathlib import Path
import os
import socket
import shutil
import subprocess
import time
import urllib.request
import zipfile

root = Path(__file__).resolve().parents[1]
out = root / "artifacts/local-p0-20261106"
out.mkdir(exist_ok=True)
out.chmod(0o700)
with socket.socket() as probe:
    if probe.connect_ex(("127.0.0.1", 9000)) == 0:
        raise SystemExit("Port 9000 is occupied; preserve its existing owner")
subprocess.run([str(root / "mvnw"), "-q", "dependency:build-classpath", "-DincludeScope=test",
                "-Dmdep.outputFile=" + str(out / "classpath.txt")], cwd=root, check=True)
runtime = out / "runtime-classes"
shutil.rmtree(runtime, ignore_errors=True)
runtime.mkdir(exist_ok=True)
with zipfile.ZipFile(root / "target/student-hub-api-0.0.1-SNAPSHOT.jar") as jar:
    for member in jar.namelist():
        if member.startswith("BOOT-INF/classes/") and not member.endswith("/"):
            target = runtime / member.removeprefix("BOOT-INF/classes/")
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(jar.read(member))
classpath = str(runtime) + ":" + (out / "classpath.txt").read_text().strip()
java_home = Path(os.environ["JAVA_HOME"]) if os.environ.get("JAVA_HOME") else Path(
    subprocess.check_output(["/usr/libexec/java_home", "-v", "21"], text=True).strip())
subprocess.run([str(java_home / "bin/javac"), "-proc:none", "-cp", classpath,
                "-d", str(runtime), str(root / "tools/local-p0/LocalP0Server.java")], check=True)
args = [str(java_home / "bin/java"), "-cp", classpath, "localp0.LocalP0Server",
        "--spring.profiles.active=dev", "--server.address=127.0.0.1", "--server.port=9000",
        "--spring.datasource.url=jdbc:h2:file:" + str(out / "database") + ";MODE=MySQL;DB_CLOSE_ON_EXIT=FALSE",
        "--spring.datasource.driver-class-name=org.h2.Driver", "--spring.datasource.username=sa",
        "--spring.datasource.password=", "--studenthub.security.session-store=memory",
        "--studenthub.schedule-sync.enabled=false", "--studenthub.rag.enabled=false",
        "--studenthub.wechat.mode=real", "--studenthub.qq.mode=real",
        "--studenthub.file.storage=local", "--studenthub.file.storage-dir=" + str(out / "files")]
with (out / "backend.log").open("w") as log:
    process = subprocess.Popen(args, cwd=root, stdout=log, stderr=subprocess.STDOUT, start_new_session=True)
(out / "backend.pid").write_text(str(process.pid))
for _ in range(90):
    if process.poll() is not None:
        raise SystemExit("Local backend exited; inspect artifacts/local-p0-20261106/backend.log")
    if "LOCAL P0 READY" in (out / "backend.log").read_text():
        with urllib.request.urlopen("http://127.0.0.1:9000/api/common/system/health", timeout=3) as response:
            (out / "health.json").write_bytes(response.read())
        for path in out.glob("database*"):
            path.chmod(0o600)
        print("LOCAL P0 READY http://127.0.0.1:9000 PID=" + str(process.pid))
        break
    time.sleep(1)
else:
    raise SystemExit("Local backend readiness timed out; inspect backend.log")
