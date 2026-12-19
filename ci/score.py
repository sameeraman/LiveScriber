import re
from statistics import mean

import jiwer

FIXTURES = ('AUD-001', 'AUD-002', 'AUD-003')
WINDOWS = ('1.5', '3', '6')


def transcript(markdown):
    parts = re.split(r'^---\s*$', markdown, flags=re.MULTILINE)
    if (len(parts) != 3 or '**Audio Device:** System Audio' not in parts[0]
            or '*Session ended at ' not in parts[2]):
        raise ValueError('Missing system-audio session header or footer')
    return re.sub(r'^## \d{2}:\d{2}$', '', parts[1], flags=re.MULTILINE).strip()


def normalize(text):
    text = re.sub(r'\bmr\.', 'mister ', text.lower())
    return ' '.join(re.findall('[a-z0-9]+', text.replace('’', '').replace("'", '')))


def evaluate(reference, actual):
    result = jiwer.process_words(normalize(reference), normalize(actual))
    return dict(accuracy=max(0, 100 * (1 - result.wer)), wer=result.wer,
                hits=result.hits, substitutions=result.substitutions,
                deletions=result.deletions, insertions=result.insertions,
                alignment=jiwer.visualize_alignment(result))


def aggregate(rows):
    if set(rows) != set(FIXTURES):
        raise ValueError('All three recordings are required')
    words = sum(r['hits'] + r['substitutions'] + r['deletions'] for r in rows.values())
    errors = sum(r['insertions'] + r['substitutions'] + r['deletions'] for r in rows.values())
    return dict(accuracy=mean(r['accuracy'] for r in rows.values()), wer=errors / words)
