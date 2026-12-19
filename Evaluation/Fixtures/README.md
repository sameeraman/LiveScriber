# Native speech benchmarks

LibriSpeech, V. Panayotov, G. Chen, D. Povey and S. Khudanpur, [OpenSLR 12](https://www.openslr.org/12/), [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Source segments in order, joined without trimming; FLAC converted to mono 16 kHz MP3 at 64 kbps. Text is the corresponding space-joined corpus reference.

| Fixture | Source | Duration before encoding |
|---|---|---:|
| AUD-001 | 1272-128104-0004 via [LibriSpeech sample](https://huggingface.co/datasets/hf-internal-testing/librispeech_asr_dummy) | 29.40 s |
| AUD-002 | test-clean 2094-142345-0018 through 0025 | 29.91 s |
| AUD-003 | test-clean 260-123286-0004 through 0009 | 29.76 s |

Check integrity here with `shasum -a 256 -c SHA256SUMS`. New recordings require a new reference and checksum, and reset the comparison baseline.
