// AppModel.swift
// Central application state and session coordinator.

import SwiftUI
import Combine
import AVFoundation

extension Notification.Name {
    static let openMainWindow = Notification.Name("LWN.openMainWindow")
}

@MainActor
final class AppModel: ObservableObject {

    // MARK: - Capture mode

    @AppStorage("captureSystemAudio") var captureSystemAudio: Bool = false

    // MARK: - Session state

    @Published var isRecording = false
    @Published var isPaused    = false
    @Published var status      = "Ready"
    @Published var sessionStartTime: Date?
    @Published var estimatedEndTime: Date?
    @Published var targetDuration: SessionDuration = .unlimited
    @Published var currentSessionFile: URL?
    @Published var liveEntries: [TranscriptEntry] = []

    // MARK: - UI

    @Published var showSettings = false
    @Published var selectedSession: CaptionSession?   // nil = live view
    @Published var viewedEntries: [TranscriptEntry] = []
    @Published var alwaysOnTop = false
    @Published var errorMessage: String?

    /// When true the transcript area is editable so the user can correct mistakes.
    @Published var isEditing = false

    // Rename dialog state
    @Published var sessionToRename: CaptionSession?
    @Published var renameText: String = ""

    // MARK: - Managers (all @MainActor by same isolation)

    let transcription  = TranscriptionManager()
    let updates = UpdateChecker()
    let sessionMgr: SessionManager
    private let evaluation: Bool
    let audioDevices   = AudioDeviceManager()

    // MARK: - Persisted settings

    @AppStorage("selectedModel")  var selectedModel = "openai_whisper-base"
    @AppStorage("defaultDuration") var defaultDurationRaw = SessionDuration.unlimited.rawValue
    @AppStorage("alwaysOnTopPref") var alwaysOnTopPref = false
    @AppStorage("shortcutEnabled") var shortcutEnabled = false

    /// Transcription window length in seconds. Lower = faster captions with less
    /// context; higher = more accurate transcription with more latency.
    @AppStorage("chunkSeconds") var chunkSeconds: Double = 1.5

    // MARK: - Internals

    private var timerTask: Task<Void, Never>?
    private var globalMonitor: Any?
    private var cancellables = Set<AnyCancellable>()

    // MARK: - Session duration

    enum SessionDuration: String, CaseIterable, Identifiable {
        case unlimited  = "No limit"
        case min30      = "30 minutes"
        case hour1      = "1 hour"
        case hour2      = "2 hours"
        case hour4      = "4 hours"

        var id: String { rawValue }

        var seconds: TimeInterval? {
            switch self {
            case .unlimited: nil
            case .min30:     30 * 60
            case .hour1:     60 * 60
            case .hour2:  2 * 60 * 60
            case .hour4:  4 * 60 * 60
            }
        }

        func deadline(from start: Date) -> Date? {
            seconds.map { start.addingTimeInterval($0) }
        }
    }

    // MARK: - Init

    init(directory: URL? = nil, evaluation: Bool = false, prepare: Bool = true) {
        self.evaluation = evaluation
        sessionMgr = SessionManager(directory: directory)
        transcription.onTranscript = { [weak self] text in
            self?.handleTranscript(text)
        }
        guard prepare else { return }
        alwaysOnTop = alwaysOnTopPref
        if let d = SessionDuration(rawValue: defaultDurationRaw) {
            targetDuration = d
        }

        // Apply the persisted transcription window to the manager.
        transcription.setChunkSeconds(chunkSeconds)

        // Load devices eagerly so the Audio settings picker isn't empty on first open
        if !evaluation { audioDevices.loadDevices() }

        // Forward TranscriptionManager's objectWillChange so every view observing
        // AppModel (including SettingsView) re-renders when the model state changes.
        transcription.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        // Forward SessionManager changes so the sidebar list refreshes when sessions
        // are added or deleted.
        sessionMgr.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        // Mirror model-load progress into the main-window status label.
        transcription.$modelState
            .sink { [weak self] state in
                guard let self, !self.isRecording else { return }
                switch state {
                case .loading:   self.status = "Loading model…"
                case .ready:     self.status = "Ready"
                case .failed:    self.status = "Ready"
                case .notLoaded: break
                }
            }
            .store(in: &cancellables)

        // Start loading the default model immediately in the background
        guard !evaluation else { return }
        updates.schedule()
        status = "Loading model…"
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.transcription.loadModel(name: self.selectedModel)
        }
    }

    // MARK: - Model loading

    func loadModelIfNeeded() {
        guard case .notLoaded = transcription.modelState else { return }
        Task { await transcription.loadModel(name: selectedModel) }
    }

    func reloadModel(name: String) {
        selectedModel = name
        Task { await transcription.loadModel(name: name) }
    }

    // MARK: - Session control

    func startSession() async {
        guard !isRecording else { return }

        if !evaluation, !(await requestMicrophonePermission()) {
            errorMessage = "Microphone permission denied. Enable it in System Settings → Privacy."
            return
        }

        guard case .ready = transcription.modelState else {
            errorMessage = "Model not ready. Please wait for it to finish loading."
            return
        }

        isRecording = true
        isPaused    = false
        status      = "Listening…"
        sessionStartTime = Date()
        liveEntries  = []
        errorMessage = nil
        selectedSession = nil
        isEditing    = false

        updateEstimatedEndTime()

        if !evaluation { audioDevices.loadDevices() }
        let route = CaptureRoute(system: captureSystemAudio, device: audioDevices.selectedDeviceID, evaluation: evaluation)
        let micName = audioDevices.selectedDeviceName
        let deviceLabel = route == .combined ? "\(micName) + System Audio"
                        : route == .system ? "System Audio" : micName
        currentSessionFile = sessionMgr.createNewSession(
            deviceName: deviceLabel,
            duration: targetDuration
        )
        viewedEntries = liveEntries

        do {
            if route == .combined {
                do {
                    try await transcription.startCombinedCapture(deviceID: audioDevices.selectedDeviceID)
                } catch {
                    let code = (error as NSError).code
                    status = "Listening\u{2026} (mic only)"
                    if code == -3801 {
                        // Permission not granted — keep toggle ON so restart will work automatically
                        errorMessage = "System audio needs Screen Recording permission.\n\n1. Open System Settings \u{2192} Privacy & Security \u{2192} Screen & System Audio Recording\n2. Enable the toggle for \"LiveScriber\"\n3. Quit the app (menu bar \u{2192} Quit), then relaunch"
                    } else {
                        captureSystemAudio = false
                        errorMessage = "System audio unavailable: \(error.localizedDescription)\nUsing mic only."
                    }
                    try transcription.startCapture(deviceID: audioDevices.selectedDeviceID)
                }
            } else if route == .system {
                try await transcription.startSystemAudioCapture()
            } else {
                try transcription.startCapture(deviceID: audioDevices.selectedDeviceID)
            }
        } catch {
            isRecording  = false
            status       = "Error"
            errorMessage = error.localizedDescription
            return
        }

        startTimer()
        openMainWindow()
    }

    func stopSession() {
        guard isRecording else { return }
        isRecording = false
        isPaused    = false
        status      = "Stopped"

        timerTask?.cancel()
        timerTask = nil
        transcription.stopCapture()

        if let file = currentSessionFile {
            sessionMgr.finalizeSession(at: file, startTime: sessionStartTime, endTime: Date())
        }
        sessionMgr.reloadSessions()
    }

    func pauseResumeSession() {
        guard isRecording else { return }
        isPaused.toggle()
        if isPaused {
            transcription.pause()
            status = "Paused"
        } else {
            transcription.resume()
            status = "Listening…"
        }
    }

    func copyLastMinute() {
        let cutoff  = Date().addingTimeInterval(-60)
        let recent  = liveEntries.filter { $0.timestamp >= cutoff }
        let text    = recent.map(\.text).joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: - Edit mode

    /// Toggles transcript editing. Leaving edit mode persists the changes to disk.
    func toggleEditMode() {
        if isEditing {
            exitEditMode(saving: true)
        } else {
            isEditing = true
        }
    }

    /// Leaves edit mode, optionally writing the edited entries back to the file that
    /// backs the currently viewed transcript (live session or a previous session).
    private func exitEditMode(saving: Bool) {
        if saving {
            let targetFile = selectedSession?.fileURL ?? currentSessionFile
            if let file = targetFile {
                sessionMgr.saveEditedTranscript(viewedEntries, to: file)
            }
            // Keep the live buffer in sync when editing the active/last session.
            if selectedSession == nil {
                liveEntries = viewedEntries
            }
        }
        isEditing = false
    }

    // MARK: - Duration helpers

    func setTargetDuration(_ d: SessionDuration) {
        targetDuration = d
        defaultDurationRaw = d.rawValue
        if isRecording { updateEstimatedEndTime() }
    }

    // MARK: - Transcription window

    func setChunkSeconds(_ seconds: Double) {
        chunkSeconds = seconds
        transcription.setChunkSeconds(seconds)
    }

    private func updateEstimatedEndTime() {
        estimatedEndTime = targetDuration.deadline(from: sessionStartTime ?? Date())
    }

    private func startTimer() {
        timerTask = Task { @MainActor in
            while !Task.isCancelled, isRecording {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, isRecording else { break }
                if let start = sessionStartTime,
                   let end = targetDuration.deadline(from: start), Date() >= end {
                    stopSession()
                }
            }
        }
    }

    // MARK: - Sidebar selection

    func selectSession(_ session: CaptionSession) {
        if isEditing { exitEditMode(saving: true) }
        selectedSession  = session
        viewedEntries    = sessionMgr.parseEntries(from: session.fileURL)
    }

    func showLiveSession() {
        if isEditing { exitEditMode(saving: true) }
        selectedSession = nil
        viewedEntries   = liveEntries
    }

    func deleteSession(_ session: CaptionSession) {
        // If the session being deleted is currently open, fall back to the live view.
        if selectedSession == session {
            showLiveSession()
        }
        sessionMgr.deleteSession(session)
    }

    // MARK: - Rename

    func beginRename(_ session: CaptionSession) {
        sessionToRename = session
        renameText = session.title ?? ""
    }

    func commitRename() {
        guard let session = sessionToRename else { return }
        let wasSelected = selectedSession == session
        sessionMgr.renameSession(session, to: renameText)
        sessionToRename = nil
        renameText = ""
        // Re-select the renamed session so it stays highlighted/open.
        if wasSelected, let updated = sessionMgr.sessions.first(where: { $0.date == session.date }) {
            selectedSession = updated
        }
    }

    func cancelRename() {
        sessionToRename = nil
        renameText = ""
    }

    // MARK: - Transcript accumulation

    private func handleTranscript(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let now = Date()
        let cal = Calendar.current
        let sameMinute = liveEntries.last.map {
            cal.isDate($0.timestamp, equalTo: now, toGranularity: .minute)
        } ?? false

        if sameMinute {
            // Same minute — grow in memory AND append continuation to file
            liveEntries[liveEntries.count - 1].text += " " + trimmed
            if let file = currentSessionFile {
                sessionMgr.appendContinuation(trimmed, to: file)
            }
        } else {
            // New minute — write timestamp heading + first sentence
            let entry = TranscriptEntry(timestamp: now, text: trimmed)
            liveEntries.append(entry)
            if let file = currentSessionFile {
                sessionMgr.appendEntry(entry, to: file)
            }
        }

        guard selectedSession == nil else { return }

        if isEditing {
            // Live editing: apply the same incremental change to the editable buffer
            // so new speech flows into the fields without discarding the user's edits.
            if sameMinute, !viewedEntries.isEmpty {
                viewedEntries[viewedEntries.count - 1].text += " " + trimmed
            } else if let latest = liveEntries.last {
                viewedEntries.append(latest)
            }
        } else {
            viewedEntries = liveEntries
        }
    }

    // MARK: - Window

    func openMainWindow() {
        for w in NSApp.windows where w.identifier?.rawValue == "main" {
            w.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        NotificationCenter.default.post(name: .openMainWindow, object: nil)
    }

    // MARK: - Global shortcut

    func registerGlobalShortcut(enabled: Bool) {
        if let monitor = globalMonitor {
            NSEvent.removeMonitor(monitor)
            globalMonitor = nil
        }
        guard enabled else { return }

        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // ⌘⇧N  — start new session
            if event.modifierFlags.contains([.command, .shift]),
               event.charactersIgnoringModifiers?.lowercased() == "n" {
                Task { @MainActor [weak self] in
                    await self?.startSession()
                }
            }
            // ⌘⇧. — stop session
            if event.modifierFlags.contains([.command, .shift]),
               event.charactersIgnoringModifiers == "." {
                Task { @MainActor [weak self] in
                    self?.stopSession()
                }
            }
        }
    }

    // MARK: - Microphone permission

    private func requestMicrophonePermission() async -> Bool {
        await Self.microphoneAccess(AVCaptureDevice.authorizationStatus(for: .audio)) {
            await AVCaptureDevice.requestAccess(for: .audio)
        }
    }

    static func microphoneAccess(_ status: AVAuthorizationStatus, request: () async -> Bool) async -> Bool {
        switch status {
        case .authorized:   return true
        case .notDetermined:
            return await request()
        default:            return false
        }
    }
}
