"""Exercise the actual GitHub Actions gate and Dart baseline checker."""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

import yaml

ROOT = Path(__file__).resolve().parents[2]
WORKFLOW = yaml.load((ROOT / '.github/workflows/verify.yml').read_text(), Loader=yaml.BaseLoader)
JOBS = WORKFLOW['jobs']
GATE = JOBS['gate']


class VerifyTests(unittest.TestCase):
    def test_required_status_covers_every_job(self):
        self.assertIn('pull_request', WORKFLOW['on'])
        self.assertIn('merge_group', WORKFLOW['on'])
        self.assertEqual(GATE['name'], 'Student Hub CI')
        self.assertEqual(GATE['if'], 'always()')
        self.assertCountEqual(GATE['needs'], set(JOBS) - {'gate'})
        self.assertEqual(GATE['steps'][0]['env']['RESULTS'], '${{ toJSON(needs) }}')

    def test_gate_exit_and_summary(self):
        for outcome in ('success', 'failure', 'skipped', 'cancelled', 'empty'):
            with self.subTest(outcome=outcome), tempfile.TemporaryDirectory() as directory:
                results = {job: {'result': 'success'} for job in GATE['needs']}
                if outcome == 'empty':
                    results.clear()
                else:
                    results['mysql']['result'] = outcome
                summary = Path(directory) / 'summary.md'
                result = subprocess.run(
                    [sys.executable, '-c', GATE['steps'][0]['run']],
                    env=dict(os.environ, RESULTS=json.dumps(results), GITHUB_STEP_SUMMARY=str(summary)),
                    capture_output=True, text=True,
                )
                self.assertEqual(result.returncode, 0 if outcome == 'success' else 1, result.stderr)
                if results:
                    self.assertIn(f'| mysql | {outcome} |', summary.read_text())
                    if outcome != 'success':
                        self.assertIn('mysql', result.stderr)
                else:
                    self.assertIn('Missing required check results', result.stderr)

    def test_analyzer_rejects_bad_input_and_new_diagnostics(self):
        diagnostic = 'WARNING|STATIC_WARNING|UNUSED_IMPORT|/repo/app/lib/ci_fixture.dart|1|1|1|New warning'
        for content, code, expected in [('', 0, 0), ('', 2, 1), ('', 3, 1),
                                        ('WARNING|malformed output', 0, 1), (diagnostic, 2, 1)]:
            with self.subTest(content=content, code=code), tempfile.TemporaryDirectory() as directory:
                log = Path(directory) / 'analyze.log'
                log.write_text(content)
                result = subprocess.run(
                    [sys.executable, ROOT / 'tools/check_dart_analysis.py', log, '--exit-code', str(code)],
                    capture_output=True, text=True,
                )
                self.assertEqual(result.returncode, expected, result.stderr)


if __name__ == '__main__':
    unittest.main()
