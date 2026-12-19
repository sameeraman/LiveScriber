import pytest
from score import FIXTURES, aggregate, evaluate, normalize, transcript


@pytest.mark.parametrize('actual,accuracy', [
    ('a b c d e f g h i j', 100), ('a b c d e f g h i x', 90),
    ('a b c d e f g h i', 90), ('a b c d e f g h i j k', 90), ('', 0)])
def test_word_errors(actual, accuracy):
    assert evaluate('a b c d e f g h i j', actual)['accuracy'] == accuracy


@pytest.mark.parametrize('text,expected', [
    ('HeLLo', 'hello'), ('  hi   there\n', 'hi there'), ('Mr. X!', 'mister x'),
    ('permit. mrna', 'permit mrna'), ("DON’T don't", 'dont dont')])
def test_normalization(text, expected):
    assert normalize(text) == expected


def test_saved_markdown():
    md = '**Audio Device:** System Audio  \n---\n## 10:30\nOne\n## 10:31\nTwo\n---\n*Session ended at noon*'
    assert normalize(transcript(md)) == 'one two'
    with pytest.raises(ValueError):
        transcript(md.replace('System Audio', 'Microphone'))
    with pytest.raises(ValueError):
        transcript(md.split('*Session')[0])


def test_silence():
    assert evaluate('', '')['accuracy'] == 100
    assert evaluate('', 'unexpected')['accuracy'] == 0


def test_insertion_floor():
    result = evaluate('yes', 'yes no no no')
    assert result['wer'] == 3 and result['accuracy'] == 0


def test_equal_weight():
    rows = dict(zip(FIXTURES, [evaluate('one', ''), evaluate('a b', 'a b'), evaluate('c d', 'c d')]))
    assert aggregate(rows) == pytest.approx({'accuracy': 200 / 3, 'wer': 0.2})


@pytest.mark.parametrize('missing', FIXTURES)
def test_incomplete(missing):
    with pytest.raises(ValueError):
        aggregate({key: evaluate('one', 'one') for key in FIXTURES if key != missing})
