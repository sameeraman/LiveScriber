import SwiftUI

/// The menu bar agent normally waits for a user action. In CI show the same content
/// immediately, and coordinate native playback through files in a fresh directory.
@MainActor enum EvaluationHost {
    static func run() {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["EVALUATION_OUTPUT"],
              let seconds = Double(env["EVALUATION_WINDOW"] ?? ""),
              seconds == TranscriptionManager.window(seconds) else { exit(64) }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let model = AppModel(directory: directory, evaluation: true)
        model.targetDuration = .unlimited
        model.transcription.setChunkSeconds(seconds)
        let content = ContentView().environmentObject(model)
        let window = NSWindow(contentViewController: NSHostingController(rootView: content))
        window.setContentSize(NSSize(width: 760, height: 520))
        window.title = "LiveScriber"
        window.center()
        window.makeKeyAndOrderFront(nil)
        app.activate(ignoringOtherApps: true)
        Task {
            do {
                try await evaluate(model, directory: directory, seconds: seconds)
                exit(0)
            } catch {
                print("Evaluation failed: \(error)")
                model.stopSession()
                exit(1)
            }
        }
        withExtendedLifetime(window) { app.run() }
    }

    private static func evaluate(_ model: AppModel, directory: URL, seconds: Double) async throws {
        func signal(_ name: String) throws {
            try Data().write(to: directory.appendingPathComponent(name), options: .withoutOverwriting)
        }
        let manager = model.transcription
        try signal("launched")
        await manager.loadModel(name: "openai_whisper-base")
        guard case .ready = manager.modelState else { throw Failure("\(manager.modelState)") }
        try signal("loaded")
        await model.startSession()
        guard model.isRecording, let file = model.currentSessionFile else {
            throw Failure(model.errorMessage ?? "Capture unavailable")
        }
        try signal("ready")
        let end = directory.appendingPathComponent("playback-ended")
        var captioned = false
        for _ in 0..<900 {
            if !model.liveEntries.isEmpty && !captioned {
                try signal("caption")
                captioned = true
            }
            if FileManager.default.fileExists(atPath: end.path) { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard captioned, FileManager.default.fileExists(atPath: end.path) else {
            throw Failure("Missing live captions or playback completion")
        }
        // Let trailing system silence complete the final window, then await any decode.
        try await Task.sleep(for: .seconds(seconds + 1))
        for _ in 0..<300 where !manager.settled {
            try await Task.sleep(for: .milliseconds(100))
        }
        guard manager.settled, manager.decodeFailures == 0, manager.captureFailure == nil,
              model.isRecording, model.viewedEntries == model.liveEntries else {
            throw Failure("Incomplete capture, decode or display")
        }
        model.stopSession()
        guard model.sessionMgr.parseEntries(from: file).map(\.text) == model.liveEntries.map(\.text) else {
            throw Failure("Saved Markdown doesn't match the displayed transcript")
        }
        try signal("saved")
        try await Task.sleep(for: .seconds(2))
    }

    private struct Failure: Error {
        let reason: String
        init(_ reason: String) { self.reason = reason }
    }
}
