"""Run the static-site regression suites on an isolated loopback server."""

import os
import subprocess
import sys
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread

ROOT = Path(__file__).resolve().parents[2]
STATIC = ROOT / 'src/main/resources/static'
SUITES = ('web_release_smoke.py', 'test_app_release_ui.py', 'test_certificate_pickup_ui.py')


class StaticFiles(SimpleHTTPRequestHandler):
    def log_request(self, code='-', size='-'):
        if isinstance(code, int) and code >= 400:
            super().log_request(code, size)


def main():
    failed = []
    with ThreadingHTTPServer(('127.0.0.1', 0), partial(StaticFiles, directory=STATIC)) as server:
        thread = Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            for suite in SUITES:
                print(f'Running {suite}', flush=True)
                env = dict(os.environ, WEB_SMOKE_URL=f'http://127.0.0.1:{server.server_port}',
                           WEB_SMOKE_OUT=str(ROOT / 'artifacts/web-smoke' / Path(suite).stem))
                result = subprocess.run([sys.executable, str(ROOT / 'tools' / suite)], cwd=ROOT, env=env)
                if result.returncode:
                    failed.append(suite)
        finally:
            server.shutdown()
            thread.join()
    if failed:
        sys.exit('Failed browser suites: ' + ', '.join(failed))


if __name__ == '__main__':
    main()
