"""Build a downloadable report even on a partial matrix. Never average missing rows."""
from hashlib import sha256
from html import escape
import json
import os
from pathlib import Path
import sys
import xml.etree.ElementTree as ET

from score import FIXTURES, WINDOWS, aggregate, evaluate, transcript


def read(path):
    file = Path(path)
    return json.loads(file.read_text()) if file.is_file() else {}


def test_summary():
    tests = read('report/tests/tests.json')
    targets = read('report/tests/coverage.json').get('targets', [])
    coverage = next((t['lineCoverage'] for t in targets if t['name'] == 'livescriber.app'), None)
    result = 'Swift tests unavailable'
    if tests:
        result = (f"Swift: {tests['passedTests']} passed · {tests['failedTests']} failed · "
                  f"{tests['skippedTests']} skipped")
        cases = sum(device['passedTests'] for device in tests.get('devicesAndConfigurations', []))
        if cases:
            result += f' ({cases} passed cases including parameters)'
    if coverage is not None:
        result += f' · app line coverage {coverage:.1%}'
    xml = Path('report/scoring/pytest.xml')
    if xml.exists():
        cases = ET.parse(xml).findall('.//testcase')
        passed = sum(len(case) == 0 for case in cases)
        result += f' · scorer: {passed}/{len(cases)} passed'
    return result


def run():
    root = Path('report')
    root.mkdir(exist_ok=True)
    fingerprint = sha256(Path('Evaluation/Fixtures/SHA256SUMS').read_bytes() + Path('ci/score.py').read_bytes()).hexdigest()
    baseline = read('previous/baseline.json')
    if baseline.get('benchmark') != fingerprint or baseline.get('commit') != os.environ['BASE_SHA']:
        baseline = {}
    summary = test_summary()
    lines = ['## LiveScriber · native system audio', '', summary, '',
             '| Base window | AUD-001 | AUD-002 | AUD-003 | Mean accuracy | Corpus WER | vs main |',
             '|---|---:|---:|---:|---:|---:|---:|']
    cards = []
    results = {}
    errors = []
    count = 0
    for window in WINDOWS:
        rows = {}
        cells = []
        for fixture in FIXTURES:
            folder = Path(f'native-{window}') / fixture
            path = root / folder
            try:
                reference = (Path('Evaluation/Fixtures') / fixture / 'reference.txt').read_text()
                actual = transcript((path / 'session.md').read_text())
                score = evaluate(reference, actual)
                saved = read(path / 'score.json')
                if not score['hits'] or saved.get('accuracy') != score['accuracy']:
                    raise ValueError('No word matches or inconsistent score')
                caption = float(saved['first_caption_s'])
                images = sorted(path.glob('*.png'))
                if len(images) != 9:
                    raise ValueError('Expected nine screenshots')
            except (ValueError, KeyError, OSError) as exc:
                cells.append('—')
                errors.append(f'{window}s {fixture}: {exc}')
                continue
            rows[fixture] = score
            count += 1
            cells.append(f"{score['accuracy']:.2f}%")
            gallery = ''.join(f'<a href="{folder}/{escape(p.name)}"><img loading="lazy" width="260" src="{folder}/{escape(p.name)}" alt="{escape(p.stem)}"></a>' for p in images)
            cards.append(f'''<details><summary>{window}s · {fixture} · {cells[-1]} · first caption {caption:.2f}s</summary>
                <audio controls src="{folder}/audio.mp3"></audio> <a href="{folder}/session.md">Saved Markdown</a>
                <p>{escape(reference)}</p><p>{escape(actual)}</p>
                <pre>{escape(score['alignment'])}</pre>{gallery}</details>''')
        if len(rows) == len(FIXTURES):
            result = aggregate(rows)
            results[window] = result
            prior = baseline.get('windows', {}).get(window)
            delta = f"{result['accuracy'] - prior['accuracy']:+.2f} pp" if prior else '—'
            cells.extend([f"**{result['accuracy']:.2f}%**", f"{result['wer']:.2%}", delta])
        else:
            cells.extend(['Incomplete', '—', '—'])
        lines.append('| ' + ' | '.join([window + ' s'] + cells) + ' |')
    ok = not errors and os.environ['CHECKS_OK'] == 'true'
    status = 'Passed' if ok else 'Incomplete or failed'
    lines[0] += f' · {status} ({count}/9)'
    if not baseline:
        lines.extend(['', 'No matching main benchmark yet.'])
    lines.extend(['', 'Accuracy is 100 × max(0, 1 − WER), averaged equally over three clips. Deltas are advisory.',
                  '', f"Commit `{os.environ['HEAD_SHA']}` · [Run and downloadable evaluation report]({os.environ['RUN_URL']})"])
    markdown = '\n'.join(lines)
    (root / 'summary.md').write_text(markdown)
    (root / 'index.html').write_text('''<!doctype html><meta charset=utf-8><title>LiveScriber evaluation</title>
        <style>body{font:16px system-ui;color:#17314a;margin:4%}details,pre{padding:1em;background:#f0f6fa;margin:1em 0}summary{cursor:pointer;font-weight:600}pre{overflow:auto}img{margin:4px}</style>
        <h1>LiveScriber · Whisper Base</h1><pre>''' + escape(markdown) + '</pre>' + ''.join(cards))
    if ok:
        (root / 'baseline.json').write_text(json.dumps({'benchmark': fingerprint, 'windows': results,
                                                       'commit': os.environ['HEAD_SHA']}, indent=2))
    print(markdown)
    if not ok:
        sys.exit('\n'.join(errors) or 'Required job unsuccessful')


if __name__ == '__main__':
    run()
