import json
from pathlib import Path

import pytest

import report
from score import FIXTURES, WINDOWS, evaluate


@pytest.fixture
def matrix(tmp_path, monkeypatch):
    monkeypatch.chdir(tmp_path)
    for key in ['HEAD_SHA', 'BASE_SHA', 'RUN_URL', 'CHECKS_OK']:
        monkeypatch.setenv(key, 'true')
    fixtures = Path('Evaluation/Fixtures')
    fixtures.mkdir(parents=True)
    (fixtures / 'SHA256SUMS').touch()
    Path('ci').mkdir()
    Path('ci/score.py').touch()
    for fixture in FIXTURES:
        (fixtures / fixture).mkdir()
        (fixtures / fixture / 'reference.txt').write_text('hello world')
        for window in WINDOWS:
            path = Path('report') / f'native-{window}' / fixture
            path.mkdir(parents=True)
            for i in range(9):
                (path / f'{i}.png').touch()
            (path / 'session.md').write_text('**Audio Device:** System Audio\n---\n## 15:12\nhello\n---\n*Session ended at noon*')
            result = evaluate('hello world', 'hello')
            (path / 'score.json').write_text(json.dumps(dict(result, first_caption_s=2)))
    return Path('report')


def test_compare_only_matching_benchmark(matrix):
    report.run()
    baseline = json.loads((matrix / 'baseline.json').read_text())
    assert baseline['windows']['3']['accuracy'] == 50
    baseline['windows']['3']['accuracy'] = 60
    previous = Path('previous/baseline.json')
    previous.parent.mkdir()
    previous.write_text(json.dumps(baseline))
    report.run()
    assert '-10.00 pp' in (matrix / 'summary.md').read_text()
    Path('Evaluation/Fixtures/SHA256SUMS').write_text('updated')
    report.run()
    assert 'No matching' in (matrix / 'summary.md').read_text()


@pytest.mark.parametrize('missing', ['score.json', 'session.md', '0.png'])
def test_incomplete_blocks_gate(matrix, missing):
    (matrix / 'native-6/AUD-002' / missing).unlink()
    with pytest.raises(SystemExit):
        report.run()
    assert '8/9' in (matrix / 'summary.md').read_text()
    assert not (matrix / 'baseline.json').exists()
