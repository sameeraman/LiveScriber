<p align="center">
  <img src="images/icon_128x128.png" width="128" height="128" alt="LiveScriber app icon">
</p>

# LiveScriber

[CI/CD architecture](#6-the-new-cicd-architecture) · [Testing and release guide](docs/ci.md)

**Real-time, on-device live captioning for macOS that writes straight to Markdown.**

LiveScriber listens to whatever your Mac is hearing — a Teams/Webex/Zoom call, a
browser video, a live broadcast, a podcast, or your own microphone — and turns it
into a live, scrolling transcript you can select and copy from as it happens.
Every session is saved as a plain Markdown file with timestamped entries, so it
drops perfectly into Obsidian or any notes app.

Transcription runs **locally on Apple Silicon** using
[WhisperKit](https://github.com/argmaxinc/WhisperKit). **No account required.
Your audio and transcripts stay on your Mac.**

<p align="center">
  <img src="images/screen_capture_1.png" width="820" alt="LiveScriber transcribing a live session, with the session browser in the sidebar">
</p>

## Too long to read? Watch this video

<p align="center">
  <a href="images/livescriber-launch.mp4"><img src="images/livescriber-launch.gif" width="820" alt="LiveScriber launch video"></a>
</p>

<p align="center">▶️ <a href="images/livescriber-launch.mp4">Watch the full video with sound</a></p>

---

## Why it exists

I take notes in Obsidian as my "second brain." In meetings and live broadcasts I
rarely want to dump a full transcript — I want to follow along, catch the
important points, and copy just those lines into my own notes instead of
re-typing them. I couldn't find an app that did exactly this, so I built one with
the help of Copilot and open-sourced it.

The idea in one line: **never miss a thing in a meeting** — watch the live
captions, and copy across only the bits that matter.

### Good for

- **Meetings** — Teams, Webex, Zoom, Google Meet (captures both the remote
  speakers *and* your mic).
- **Live broadcasts / streams** — grab quotes and ideas as they're said.
- **Podcasts, videos, lectures** — pull highlights without scrubbing back.
- **Accessibility** — a persistent, always-on-top caption window.

---

## Features

- **Live, near real-time transcription** — short audio chunks are decoded on a
  background task so text appears with minimal delay.
- **Captures system audio *and* microphone** — system audio via
  ScreenCaptureKit's `SCStream` grabs the mixed output of every running app
  (calls, browser, music). You can run system audio and a mic input at the same
  time.
- **Audio input picker** — choose which input device to use from a dropdown in
  Settings; system-audio capture is a separate toggle.
- **Writes to Markdown as it goes** — each session is a `.md` file named with its
  date/time, transcript appended under per-minute `## HH:mm` headings.
- **Menu-bar app** — lives in the top menu bar with no Dock clutter; start a new
  caption straight from the menu.
- **Session browser** — every past session is listed in the left sidebar. Click
  to load it into the main view (when nothing is recording).
- **Rename & delete sessions** — right-click any session to rename it or move it
  to the Trash (reversible).
- **Recording lock** — while a session is live you can't accidentally navigate
  away; starting a caption jumps straight to the active session.
- **Select & copy anything** — the transcript is fully selectable, including
  across minute boundaries, plus a one-click **Copy Last Minute** action.
- **Session time limits** — set an auto-stop of 30 min / 1 h / 2 h / 4 h (or no
  limit); an estimated end time is shown and you can change it mid-session.
- **Always-on-top** — pin the window above everything else (Settings toggle).
- **Global shortcut** — start a new caption with **⌘⇧N** (enable in Settings).
- **Selectable Whisper models** — download on demand and switch between them.

---

## How it works

<p align="center">
  <img src="images/architecture.png"  alt="LiveScriber transcribing application architecture">
</p>


All transcription happens on-device. The only file the app writes is the Markdown
transcript for each session.

---

## Models

WhisperKit models are downloaded on demand and cached locally. Available options:

| Model | Notes |
|---|---|
| `openai_whisper-tiny` | Fastest, lowest accuracy |
| `openai_whisper-base` | **Default** — good speed/accuracy balance |
| `openai_whisper-small` | More accurate, slower |
| `openai_whisper-medium` | Higher accuracy |
| `openai_whisper-large-v3-v20240930_turbo` | Large accuracy, tuned for speed |
| `openai_whisper-large-v2` / `openai_whisper-large-v3` | Highest accuracy, heaviest |

Pick a model in **Settings**; the first use of a model downloads it.

---

## Privacy & permissions

LiveScriber runs **without the App Sandbox** so it can capture system audio and
write transcripts to disk. On first launch macOS will ask for:

- **Microphone** — to capture your input device.
- **Screen Recording** — required by ScreenCaptureKit to capture system audio
  (this is how macOS gates system-audio access; no screen content is recorded).

Speech processing is local. Model downloads and update checks use the network.
The update checker requests public release metadata from GitHub, without audio,
transcripts or account credentials.

## Updating an existing installation

Stop any active session and choose **Quit LiveScriber** from the menu bar.
Download `LiveScriber.zip` from the [latest release](../../releases/latest),
unzip it and drag the new app into the same folder as your previous copy.
Choose **Replace**, then open it. No uninstall is needed. Saved transcripts in
`~/Documents/livescriber/`, settings and cached models live outside the app.
macOS may ask for permissions again because releases are ad-hoc signed.

Starting with 1.3.0, LiveScriber checks GitHub for a stable release on first
launch and once a day thereafter. Use **Check for Updates…** in the menu bar to
check immediately or turn off **Check Automatically Every Day**. A new release
appears in the menu and in the idle window. Dismissing the banner hides it for
that version only. Updates are never installed automatically.

---

## Install (download a release)

The release binaries are **ad-hoc signed** (built with a free Apple account), so
macOS Gatekeeper will warn that the app "can't be checked for malicious
software." This is expected. To open it:

1. Download `LiveScriber.zip` (or `.dmg`) from the
   [Releases](../../releases) page and unzip it.
2. Move `LiveScriber.app` to `/Applications`.
3. **Right-click** the app → **Open**, then click **Open** in the dialog.
   (Double-clicking will only show a "cannot be opened" error the first time.)

If right-click → Open still won't work (newer macOS), remove the quarantine flag
from Terminal:

```sh
xattr -dr com.apple.quarantine /Applications/LiveScriber.app
```

Then launch it normally. You only need to do this once per download.

---

## Usage

1. Launch LiveScriber — it appears in the **menu bar**.
2. Open the main window and pick your audio source in **Settings**
   (system audio, a mic, or both) and a model.
3. Press **Start** (or **⌘⇧N**) to begin a new session — a timestamped Markdown
   file is created automatically.
4. Watch the live transcript. **Select and copy** any text, or use
   **Copy Last Minute**.
5. Optionally set a **time limit** so the session auto-stops.
6. Press **Stop** to end. The session appears in the left sidebar, where you can
   **click to reopen**, **right-click to rename**, or **delete** it.

Transcripts are saved as Markdown, ready to paste into Obsidian or any notes app.

---

## Build from source

Requirements: macOS with Xcode, and an internet connection (WhisperKit and its
models are fetched on first build/run).

```sh
git clone <this-repo-url>
cd livescriber
open livescriber.xcodeproj
```

Press **Run** in Xcode. By default the project signs **ad-hoc** ("Sign to Run
Locally"), so it builds with no Apple Developer account required.

### Optional: stable local signing

With ad-hoc signing, the code signature changes on every build, so macOS
re-prompts for Microphone / Screen Recording permission each time. To avoid that,
sign with your own Apple Development certificate:

1. Copy the template:
   ```sh
   cp Local.xcconfig.example Local.xcconfig
   ```
2. Fill in your team ID and certificate hash (both are git-ignored):
   ```sh
   security find-identity -v -p codesigning
   ```
   Use the long hex hash as `CODE_SIGN_IDENTITY`, and the certificate's OU as
   `DEVELOPMENT_TEAM`:
   ```sh
   security find-certificate -c "Apple Development" -p | openssl x509 -noout -subject
   ```
3. Build. `Local.xcconfig` overrides the ad-hoc defaults in `Signing.xcconfig`
   and is never committed.

---

## Tech stack

- **Swift + SwiftUI** — native macOS app (menu-bar agent, `NavigationSplitView`).
- **WhisperKit** — on-device speech-to-text on Apple Silicon.
- **AVAudioEngine** — microphone capture, resampled to 16 kHz mono.
- **ScreenCaptureKit (`SCStream`)** — system-audio capture.
- **Combine** — reactive app state.

---

## 6. The new CI/CD architecture

Every pull request builds LiveScriber and tests the app and scoring code.
After the owner approves the run, three GitHub-hosted Macs play the same three
MP3s through macOS system audio. Each Mac uses a different Whisper Base caption
window. The PR report shows how accurately LiveScriber transcribed each clip
and how the results compare with `main`.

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

**Approving the evaluation does not merge the PR.** Missing test evidence blocks
the merge. Accuracy changes are advisory: the owner reviews the scores,
screenshots and transcripts before deciding whether to merge.

See the **[CI/CD guide](docs/ci.md)** for the workflows, scoring example,
local commands and release checklist, or [view a real PR report](https://github.com/sameeraman/LiveScriber/pull/4#issuecomment-7878469073).

---

## Roadmap / ideas

Contributions welcome. Some directions being considered:

- Custom, user-assignable keyboard shortcuts.
- Richer multi-device mixing and per-source labelling.
- Speaker segmentation / diarization.
- Export helpers (copy as Markdown block, send to Obsidian).

Have an idea or found a bug? Open an issue or a pull request.

---

## Contributing

Issues and pull requests are welcome. Please keep changes focused and describe
the scenario you're improving.

---

## License

See [LICENSE](LICENSE).
