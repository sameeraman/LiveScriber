# Pull requests and releases

## Reviewing a PR

1. **Build and tests** runs the shared Xcode scheme on `macos-26`, checks Swift test results, exports app coverage, builds the ad-hoc signed Release app, and verifies its signature. **Scorer and fixtures** verifies the benchmark checksums and tests scoring and reporting on Linux. Neither job needs a Whisper model.
2. Inspect the exact commit, including changes to the workflows, fixtures and scoring code. In the Actions run, use **Review deployments → native-evaluation** to approve. The GitHub environment requires `sameeraman`; there are no model API credentials. New pushes cancel the prior PR run and require approval again. Fork workflows may also need GitHub's standard contributor approval.
3. Three isolated ARM64 Macs each play all three recordings sequentially through `afplay`, with Whisper Base at 1.5, 3 or 6 seconds. This is system audio only. No direct MP3 decoding or microphone recording substitutes for ScreenCaptureKit. First-caption time includes the recording's initial silence and app/driver scheduling, not model download.
4. **LiveScriber quality** requires the automatic jobs, approval, nine completed native sessions, screenshots, live text, a matching saved transcript and at least one aligned word per clip. Missing evidence fails the gate. Review the accuracy and regression deltas yourself: no statistically calibrated WER threshold exists yet. GitHub posts a PR comment and links to the run. Download `evaluation-report`, unzip and open `index.html` locally for audio, alignments, screenshots and Markdown. An unsuccessful run may include only partial evidence.
5. The owner makes the merge decision. The pipeline does not auto-merge. GitHub won't let the author approve their own PR as a code reviewer; the separate environment review allows the owner to approve evaluation of their own commits.

### Scores

[Three independent references](../Evaluation/Fixtures/README.md) are compared with saved Markdown. The scorer removes timestamps and metadata, lowercases English words, strips punctuation and expands `Mr.`. Each clip gets `100 × max(0, 1 − WER)`, with WER = (substitutions + deletions + insertions) / reference words. Each window gets the arithmetic mean of its three scores. Corpus WER weights by word count. Scores can vary with live chunk boundaries. Compare the same window across revisions before changing the default.

The first merge establishes the baseline. Subsequent PRs use the Actions artifact for their exact `main` base SHA if fixtures and scorer match. A missing/expired baseline or a changed benchmark is labeled, not treated as zero. Baseline retention follows repository artifact settings.

## Running locally

On Apple Silicon with Xcode 26.6 and macOS 26.5 or later, from the project root:

```sh
bash ci/build.sh test  # use an empty results/Tests.xcresult destination
bash ci/build.sh release
python3 -m venv .build/eval
.build/eval/bin/pip install jiwer==4.0.0 pytest
.build/eval/bin/python -m pytest ci
(cd Evaluation/Fixtures && shasum -a 256 -c SHA256SUMS)
```

For a real evaluation on an isolated, quiet test desktop with Screen & System Audio Recording access, ensure `results/AUD-*` doesn't already exist, then run:

```sh
.build/eval/bin/python ci/native.py build/Build/Products/Release/livescriber.app/Contents/MacOS/livescriber 3
```

This records full desktop screenshots as well as system audio transcripts. The controller starts `--evaluation-mode` with `EVALUATION_WINDOW` and a fresh `EVALUATION_OUTPUT` for each clip. Normal startup retains menu-bar operation, microphone permission checks and user-selected input. The evaluation host presents the real SwiftUI content and saves to the run folder, not Documents. It waits for final processing to settle or fails the run.

## Publishing

`Promote tested main` runs after a merge. It finds the successful PR run, compares the tested Git tree with the merged tree, and saves its benchmark for the next PR. If `v<MARKETING_VERSION>` doesn't exist, it rebuilds that tree in Release configuration, verifies the bundle version and signature, and publishes the ZIP, SHA256SUMS and `releases/<version>.md` on GitHub. Existing tags are left alone. To retry, dispatch the workflow on `main`. Keep `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in sync in both Xcode configurations. The signing mode is ad hoc; publication does not notarize the app.

Repository configuration outside Git: protect `main` with a PR requirement and the required `LiveScriber quality` and `Build and tests` checks, require up-to-date branches, and configure the `native-evaluation` environment with the owner as required reviewer. A re-created environment must have its approval rules restored before running PRs.
