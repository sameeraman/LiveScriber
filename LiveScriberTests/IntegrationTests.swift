import ScreenCaptureKit
import SwiftUI
import Testing
@testable import livescriber

@MainActor struct IntegrationTests {
    @Test func systemOutputOnly() {
        let config = SystemAudioCapture.configuration()
        #expect(config.capturesAudio)
        #expect(!config.captureMicrophone)
        #expect(config.excludesCurrentProcessAudio)
        #expect(config.channelCount == 1)
    }

    @Test func captureErrorsAreActionable() {
        let denied = SystemAudioCapture.SCKError.permissionDenied(underlying: "code -3801")
        #expect(denied.localizedDescription.contains("Privacy"))
        #expect(denied.localizedDescription.contains("-3801"))
        #expect(SystemAudioCapture.SCKError.noDisplay.localizedDescription.contains("display"))
    }

    @Test func evaluationDoesNotStartWithoutModel() async {
        let model = AppModel(evaluation: true, prepare: false)
        await model.startSession()
        #expect(!model.isRecording)
        #expect(model.errorMessage?.contains("Model not ready") == true)
        #expect(model.currentSessionFile == nil)
    }

    @Test func reentrantStartDoesNotResetTranscript() async {
        let model = AppModel(evaluation: true, prepare: false)
        model.isRecording = true
        model.transcription.onTranscript("keep me")
        await model.startSession()
        #expect(model.viewedEntries.first?.text == "keep me")
        #expect(model.errorMessage == nil)
    }

    @Test(arguments: AppModel.SessionDuration.allCases)
    func deadlineUsesSessionStart(duration: AppModel.SessionDuration) {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let end = duration.deadline(from: start)
        #expect(end?.timeIntervalSince(start) == duration.seconds)
        #expect((end == nil) == (duration == .unlimited))
    }

    @Test(arguments: ["hello", "こんにちは", "café", "1:2", "🎙️ notes", "foo / bar"])
    func reopenedTranscript(text: String) throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let model = AppModel(directory: dir, prepare: false)
        model.isRecording = true
        model.currentSessionFile = model.sessionMgr.createNewSession(deviceName: "System Audio", duration: .unlimited)
        model.transcription.onTranscript(text)
        model.stopSession()
        let reopened = AppModel(directory: dir, prepare: false)
        reopened.sessionMgr.reloadSessions()
        let session = try #require(reopened.sessionMgr.sessions.first)
        reopened.selectSession(session)
        #expect(reopened.viewedEntries.map(\.text) == [text])
        reopened.beginRename(session)
        reopened.cancelRename()
        #expect(reopened.sessionToRename == nil)
        reopened.showLiveSession()
        #expect(reopened.viewedEntries.isEmpty)
    }

    @Test(arguments: ["Caption_2026-10-01_12-00-00.txt", "Caption_bad.md", "notes.md", ".hidden.md"])
    func ignoresOtherFiles(name: String) throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data().write(to: dir.appendingPathComponent(name))
        let manager = SessionManager(directory: dir)
        manager.reloadSessions()
        #expect(manager.sessions.isEmpty)
    }

    @Test func newestSessionFirst() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for day in [15, 12, 20] {
            try Data().write(to: dir.appendingPathComponent("Caption_2026-10-\(day)_12-00-00__Day \(day).md"))
        }
        let manager = SessionManager(directory: dir)
        manager.reloadSessions()
        #expect(manager.sessions.map(\.displayName) == ["Day 20", "Day 15", "Day 12"])
    }

    @Test(arguments: [false, true], ["empty", "listening", "paused", "editing", "saved"])
    func transcriptWindowLayout(compact: Bool, state: String) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let model = AppModel(directory: dir, prepare: false)
        model.isRecording = ["listening", "paused"].contains(state)
        if state == "paused" { model.pauseResumeSession() }
        if state != "empty" { model.transcription.onTranscript(String(repeating: "a long caption ", count: 30)) }
        if state == "editing" { model.toggleEditMode() }
        let host = NSHostingController(rootView: ContentView().environmentObject(model))
        host.view.setFrameSize(compact ? NSSize(width: 650, height: 430) : NSSize(width: 900, height: 640))
        host.view.layoutSubtreeIfNeeded()
        #expect(host.view.fittingSize.width <= host.view.frame.width + 1)
        #expect(host.view.fittingSize.height <= host.view.frame.height + 1)
    }
}
