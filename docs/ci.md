# LiveScriber CI/CD: from pull request to release

[README](../README.md) · [GitHub Actions runs](https://github.com/sameeraman/LiveScriber/actions)

The pipeline answers two questions before a merge: does the app work, and how
well does it transcribe audio played by another macOS process? The first checks
run automatically. The repository owner approves the native benchmark and then
makes a separate decision about merging.

## Architecture diagram

```mermaid
flowchart TD
    A[Pull request created or updated] --> B[GitHub Actions]
    B --> C[macos-26: Xcode build and Swift tests]
    B --> D[Ubuntu: scorer tests and fixture checksums]
    C --> E{Automatic checks passed?}
    D --> E
    E -- No --> F[Report failure and block merge]
    E -- Yes --> G[Request approval from sameeraman]
    G --> H{Approve native evaluation?}
    H -- Rejected --> F
    H -- Yes --> I[Native audio evaluation matrix]
    I --> J[macos-26: Base 1.5 s]
    I --> K[macos-26: Base 3 s]
    I --> L[macos-26: Base 6 s]
    J --> M[Play three MP3s]
    K --> N[Play three MP3s]
    L --> O[Play three MP3s]
    M --> P[Aggregate nine evaluations]
    N --> P
    O --> P
    P --> Q[Calculate accuracy and word error rate]
    Q --> R[Compare with matching main baseline]
    R --> S[Generate HTML report and update PR]
    S --> T{Quality checks passed?}
    T -- No --> F
    T -- Yes --> U[Owner reviews results]
    U -- Owner merges PR --> V[Verify merged source tree]
    V --> W[Store new evaluation baseline]
    W --> X{New version?}
    X -- No --> Y[Keep existing release]
    X -- Yes --> Z[Build and verify release]
    Z --> AA[Publish GitHub Release]

    style G fill:#fff2cc,color:#000
    style I fill:#d9eaff,color:#000
    style Q fill:#e9d8fd,color:#000
    style S fill:#d5f5e3,color:#000
    style AA fill:#b7e4c7,color:#000
```

## Where the pipeline lives

| Workflow | Trigger | Responsibility |
|---|---|---|
| [LiveScriber PR](../.github/workflows/pr.yml) | PR opened, reopened or updated | Build, test, request approval, run the native matrix, verify evidence and post the report for same-repository PRs. |
| [Publish fork evaluation](../.github/workflows/fork-report.yml) | A fork PR run completes | Match the run to the open PR and post numeric results. This job has comment permission but never checks out or executes contributor code. |
| [Promote tested main](../.github/workflows/release.yml) | Push to `main` after merge, or manual retry on `main` | Verify the tested tree, store a baseline and publish a release for a new version. |

## Reviewing a PR

1. **Build and tests** runs the shared Xcode scheme on `macos-26`, checks Swift test results, exports app coverage, builds the ad-hoc signed Release app, and verifies its signature. **Scorer and fixtures** verifies the benchmark checksums and tests scoring and reporting on Linux. Neither job needs a Whisper model.
2. Inspect the exact commit, including changes to the workflows, fixtures and scoring code. In the Actions run, use **Review deployments → native-evaluation** to approve. The GitHub environment requires `sameeraman`; there are no model API credentials. New pushes cancel the prior PR run and require approval again. Fork workflows may also need GitHub's standard contributor approval.
3. Three isolated ARM64 Macs each play all three recordings sequentially through `afplay`, with Whisper Base at 1.5, 3 or 6 seconds. This is system audio only. No direct MP3 decoding or microphone recording substitutes for ScreenCaptureKit. First-caption time includes the recording's initial silence and app/driver scheduling, not model download.
4. **LiveScriber quality** requires the automatic jobs, approval, nine completed native sessions, screenshots, live text, a matching saved transcript and at least one aligned word per clip. Missing evidence fails the gate. Review the accuracy and regression deltas yourself: no statistically calibrated WER threshold exists yet. GitHub posts a PR comment and links to the run. Download `evaluation-report`, unzip and open `index.html` locally for audio, alignments, screenshots and Markdown. An unsuccessful run may include only partial evidence.
5. The owner makes the merge decision. The pipeline does not auto-merge. GitHub won't let the author approve their own PR as a code reviewer; the separate environment review allows the owner to approve evaluation of their own commits.

## What the nine native evaluations exercise

The matrix runs three jobs in parallel. Each job unpacks the same signed Release
build and plays `AUD-001`, `AUD-002` and `AUD-003` **one at a time** so the audio
streams cannot overlap. Each job uses a fixed caption window: 1.5, 3 or 6 seconds.

1. [The controller](../ci/native.py) starts [the foreground evaluation host](../livescriber/EvaluationHost.swift) with a fresh output directory. It waits for the SwiftUI window, Whisper Base and system capture to be ready before starting `afplay`.
2. [ScreenCaptureKit](../livescriber/SystemAudioCapture.swift) captures the system output. The app uses the delivered sample rate to convert it to 16 kHz and sends the samples through the normal [transcription loop](../livescriber/TranscriptionManager.swift). No external transcription service is involved.
3. The controller captures nine screenshots per recording: launch, model loaded, capture ready, first caption, three progress points, playback complete and session saved. A complete matrix produces **81 screenshots**.
4. After playback the app waits for pending decoding, stops the session and checks that the saved Markdown matches the visible transcript. The [scorer](../ci/score.py) reads that Markdown, not text supplied directly by the model.
5. [The report generator](../ci/report.py) recomputes each score, checks the evidence and produces the PR summary, downloadable HTML report and, on success, baseline data.

Microphone selection, permission handling and capture routing are covered by
[Swift tests](../LiveScriberTests/AudioTests.swift). The native benchmark measures
system audio only; it does not assess a physical microphone.

## Reading the scores

[Three independent references](../Evaluation/Fixtures/README.md) are compared with saved Markdown. The scorer removes timestamps and metadata, lowercases English words, strips punctuation and expands `Mr.`. Each clip gets `100 × max(0, 1 − WER)`, with WER = (substitutions + deletions + insertions) / reference words. Each window gets the arithmetic mean of its three scores. Corpus WER weights by word count. Scores can vary with live chunk boundaries. Compare the same window across revisions before changing the default.

For example, the [v1.3.0 PR report](https://github.com/sameeraman/LiveScriber/pull/4#issuecomment-7878469073) showed these results:

| Whisper Base window | AUD-001 | AUD-002 | AUD-003 | Mean accuracy | Corpus WER | vs. main |
|---|---:|---:|---:|---:|---:|---:|
| 1.5 s | 70.59% | 72.09% | 86.67% | 76.45% | 22.95% | +2.36 pp |
| 3 s | 69.12% | 81.40% | 82.22% | 77.58% | 21.72% | −8.38 pp |
| 6 s | 80.88% | 86.05% | 92.22% | 86.38% | 13.11% | −0.04 pp |

The 3-second mean fell from 85.96% to 77.58%, a drop of **8.38 percentage
points**. All nine evaluations still passed because they completed with valid
evidence. A green check does not guarantee an accuracy improvement. Inspect the
per-clip word alignments and first-caption times before deciding whether the
change is acceptable.

The first merge establishes the baseline. Subsequent PRs use the `baseline-<SHA>`
Actions artifact for their exact `main` base commit only when the fixture checksum
manifest and scorer match. A missing or expired baseline, or a changed benchmark,
is shown as `—`, not zero. Retention follows the repository's artifact settings.

## Finding results and diagnosing failures

Open the Actions run linked from the PR comment. Under **Artifacts**, download
`evaluation-report`, extract the whole directory and open `index.html`. The page
uses relative links to the recordings, screenshots and Markdown files.

| Symptom | Where to look |
|---|---|
| Build or tests failed | Open **Build and tests** and, if available, the `test-diagnostics` Xcode result bundle. For reference or scorer failures, open **Scorer and fixtures**. |
| Waiting for approval | Check the latest commit in **Review deployments**. Approving an earlier run does not approve a newer push. |
| Missing score or screenshots | Open the affected **Native audio** job. In `native-<window>/<fixture>/`, inspect `application.log`, screenshots, `session.md` and `score.json` where available. Missing clips are never averaged away. |
| No release after merge | Check **Promote tested main → certify**. The merged tree must match the tested tree and the version must not already have a tag. |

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

## Publishing a release

1. For a new release, update `MARKETING_VERSION` and increment `CURRENT_PROJECT_VERSION` in both Xcode configurations. Add `releases/<version>.md` (for example, [1.3.0](../releases/1.3.0.md)). Leave the version unchanged for documentation-only merges.
2. After the owner merges, **certify** locates the successful PR run, compares the tested and merged Git trees and records the new baseline. If the version tag already exists, publication stops here.
3. **package** rebuilds on `macos-26` using [ci/build.sh](../ci/build.sh), verifies the signature and bundle version, and generates `LiveScriber.zip` and `SHA256SUMS`. Signing is ad hoc; this does not notarize the app.
4. **publish** verifies the checksum and creates the GitHub Release at the merged commit using the release notes. To retry, dispatch **Promote tested main** on `main`.

## GitHub settings outside the repository

These controls live in GitHub settings, not in the workflow files. Restore them
if recreating the repository or environment.

- **`native-evaluation` environment:** `sameeraman` is the required reviewer. Self-review is allowed for the owner's own evaluation runs; administrator bypass of the environment is disabled.
- **LiveScriber reviewed main:** requires an up-to-date PR, resolved review conversations and four checks: `Build and tests`, `Scorer and fixtures`, `Approve native evaluation` and `LiveScriber quality`. Force pushes and branch deletion are blocked. There are no bypass actors for these requirements.
- **Main: owner merge only:** restricts updates to repository administrators through PRs only. `sameeraman` is currently the sole administrator. Recheck this role if repository ownership or access changes.
