import Foundation
import Testing
@testable import livescriber

@MainActor struct SessionTests {
    @Test(arguments: [("00:00", 0), ("09:01", 9), ("12:00 AM", 0), ("12:00 PM", 12),
                      ("1:25 PM", 13), ("2:35\u{202F}PM", 14), ("3:35\u{00A0}PM", 15),
                      ("4:00pm", 16), (" 23:59 ", 23)])
    func heading(value: String, hour: Int) throws {
        let day = Date(timeIntervalSince1970: 1_700_000_000)
        let time = try #require(SessionManager.parseHeadingTime(value, onDay: day))
        #expect(Calendar.current.isDate(day, inSameDayAs: time))
        #expect(Calendar.current.component(.hour, from: time) == hour)
    }

    @Test(arguments: ["", "not a timestamp", "90:99", "---"])
    func badHeading(value: String) {
        #expect(SessionManager.parseHeadingTime(value, onDay: Date()) == nil)
    }

    @Test(arguments: AppModel.SessionDuration.allCases)
    func lifecycle(duration: AppModel.SessionDuration) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let manager = SessionManager(directory: directory)
        let file = manager.createNewSession(deviceName: "System Audio", duration: duration)
        #expect(manager.sessions.count == 1)
        #expect(manager.parseEntries(from: file).isEmpty)
        let start = Date()
        manager.appendEntry(TranscriptEntry(timestamp: start, text: "Café"), to: file)
        manager.appendContinuation("東京", to: file)
        manager.appendEntry(TranscriptEntry(timestamp: start.addingTimeInterval(60), text: "Next"), to: file)
        manager.finalizeSession(at: file, startTime: start, endTime: start.addingTimeInterval(125))
        var entries = manager.parseEntries(from: file)
        try #require(entries.map(\.text) == ["Café 東京", "Next"])
        entries[0].text = "Edited"
        manager.saveEditedTranscript(entries, to: file)
        let markdown = try String(contentsOf: file, encoding: .utf8)
        #expect(markdown.contains("System Audio"))
        #expect(markdown.contains(duration.rawValue))
        #expect(markdown.contains("2m 5s"))
        #expect(manager.parseEntries(from: file).map(\.text) == ["Edited", "Next"])
        let times: [TimeInterval?] = [nil, 1800, 3600, 7200, 14400]
        #expect(duration.seconds == times[AppModel.SessionDuration.allCases.firstIndex(of: duration)!])
    }

    @Test(arguments: [("Hello", "Hello"), (" Test ", "Test"), ("one___two", "one_two"),
                      ("a/b:c", "abc"), ("*?<>|", ""), ("東京", "東京")])
    func rename(title: String, expected: String) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(directory: directory, prepare: false)
        let manager = model.sessionMgr
        _ = manager.createNewSession(deviceName: "Mic", duration: .unlimited)
        let session = try #require(manager.sessions.first)
        model.selectSession(session)
        model.beginRename(session)
        model.renameText = title
        model.commitRename()
        #expect((model.selectedSession?.title ?? "") == expected)
        #expect(model.selectedSession?.date == session.date)
        #expect(model.sessionToRename == nil)
        #expect(manager.sessions.count == 1)
    }

    @Test func liveEditing() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(directory: directory, prepare: false)
        let file = model.sessionMgr.createNewSession(deviceName: "System Audio", duration: .unlimited)
        model.currentSessionFile = file
        model.transcription.onTranscript(" \n")
        #expect(model.liveEntries.isEmpty)
        model.transcription.onTranscript("Original")
        model.toggleEditMode()
        model.viewedEntries[0].text = "Correction"
        model.transcription.onTranscript("continued")
        model.toggleEditMode()
        #expect(model.liveEntries.map(\.text).joined(separator: " ") == "Correction continued")
        #expect(model.sessionMgr.parseEntries(from: file).map(\.text) == model.liveEntries.map(\.text))
    }

    @Test func pauseAndStop() {
        let model = AppModel(prepare: false)
        model.pauseResumeSession()
        #expect(!model.isPaused)
        model.isRecording = true
        model.pauseResumeSession()
        #expect(model.isPaused)
        model.pauseResumeSession()
        #expect(model.status == "Listening…")
        model.stopSession()
        model.stopSession()
        #expect(!model.isRecording && !model.isPaused)
        #expect(model.status == "Stopped")
    }
}
