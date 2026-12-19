"""Run the real app and macOS player as independent processes on a fresh desktop."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

from score import FIXTURES, WINDOWS, evaluate, transcript


def screenshot(out, name):
    path = out / f'{name}.png'
    subprocess.run(['screencapture', '-x', path], check=True, timeout=10)
    if not path.is_file() or path.stat().st_size < 1024:
        raise RuntimeError(f'No screenshot: {name}')


def stop(process):
    if process and process.poll() is None:
        process.kill()
        process.wait()


def run(binary, window, fixture, out):
    out.mkdir(parents=True)
    for name in ('audio.mp3', 'reference.txt'):
        shutil.copyfile(Path('Evaluation/Fixtures') / fixture / name, out / name)
    env = dict(os.environ, EVALUATION_OUTPUT=str(out.resolve()), EVALUATION_WINDOW=window)
    player = None
    with (out / 'application.log').open('w') as log:
        app = subprocess.Popen([binary, '--evaluation-mode'], env=env, stdout=log, stderr=log)

        def wait_for(marker, timeout):
            deadline = time.monotonic() + timeout
            while not (out / marker).exists():
                if app.poll() is not None or time.monotonic() > deadline:
                    raise RuntimeError(f'{fixture}: failed waiting for {marker}; see application.log')
                time.sleep(0.1)

        try:
            for marker, timeout in [('launched', 30), ('loaded', 240), ('ready', 30)]:
                wait_for(marker, timeout)
                screenshot(out, marker)
            start = time.monotonic()
            player = subprocess.Popen(['afplay', out / 'audio.mp3'])
            first = None
            milestones = [7.5, 15, 22.5]
            while player.poll() is None:
                elapsed = time.monotonic() - start
                if elapsed > 45 or app.poll() is not None:
                    raise RuntimeError('Playback timeout or app stopped')
                if first is None and (out / 'caption').exists():
                    first = round(elapsed, 2)
                    screenshot(out, 'first-caption')
                if milestones and elapsed >= milestones[0]:
                    screenshot(out, f'progress-{int(milestones.pop(0) / 0.3)}')
                time.sleep(0.1)
            if player.returncode or first is None or milestones or time.monotonic() - start < 28:
                raise RuntimeError('Incomplete MP3 playback or no live caption')
            screenshot(out, 'playback-complete')
            (out / 'playback-ended').touch()
            wait_for('saved', 50)
            screenshot(out, 'saved-session')
            if app.wait(timeout=10):
                raise RuntimeError('Application exited unsuccessfully')
        finally:
            stop(player)
            stop(app)
    session, = out.glob('Caption_*.md')
    session.rename(out / 'session.md')
    result = evaluate((out / 'reference.txt').read_text(), transcript((out / 'session.md').read_text()))
    result['first_caption_s'] = first
    (out / 'score.json').write_text(json.dumps(result, indent=2))
    print(fixture, result, flush=True)


if __name__ == '__main__':
    binary, window = sys.argv[1:]
    if window not in WINDOWS:
        raise ValueError(window)
    failures = []
    for fixture in FIXTURES:
        try:
            run(binary, window, fixture, Path('results') / fixture)
        except Exception as error:
            print(f'::error::{fixture}: {error}', flush=True)
            failures.append(fixture)
    if failures:
        sys.exit('Incomplete: ' + ', '.join(failures))
