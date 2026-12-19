import AVFoundation
import Testing
@testable import livescriber

struct AudioTests {
    @Test(arguments: [8_000, 16_000, 22_050, 32_000, 44_100, 48_000, 88_200, 96_000])
    func preservesPitchAndDuration(rate: Int) {
        let source = (0..<rate).map { Float(sin(2 * .pi * 440 * Double($0) / Double(rate))) }
        let output = SystemAudioCapture.whisperSamples(source, deliveredRate: Double(rate))
        #expect(output.count == 16_000)
        let crossings = zip(output, output.dropFirst()).filter { $0 <= 0 && $1 > 0 }
        #expect(crossings.count == 440)
    }

    @Test func sampleMetadata() {
        let signal = [Float](repeating: -0.4, count: 441)
        #expect(SystemAudioCapture.whisperSamples(signal, deliveredRate: nil).count == 160)
        #expect(SystemAudioCapture.whisperSamples(signal, deliveredRate: 16_000) == signal)
        #expect(SystemAudioCapture.whisperSamples([], deliveredRate: 48_000).isEmpty)
        #expect(SystemAudioCapture.whisperSamples([1], deliveredRate: 48_000).isEmpty)
    }

    @Test(arguments: [0.0, -1, .infinity, .nan])
    func invalidRate(rate: Double) {
        #expect(SystemAudioCapture.whisperSamples([1], deliveredRate: rate).isEmpty)
    }

    @Test(arguments: [(-1.0, 1.5), (0, 1.5), (1.5, 1.5), (3, 3), (6, 6), (8, 8), (99, 8)])
    func window(input: Double, expected: Double) {
        #expect(TranscriptionManager.window(input) == expected)
    }

    @Test(arguments: [0, 1, 9, 10, 11, 19, 20, 21, 50])
    func chunkBoundaries(count: Int) {
        let original = (0..<count).map { Float($0) }
        var samples = original
        let chunk = TranscriptionManager.takeChunk(&samples, minimum: 10)
        #expect(chunk + samples == original)
        #expect(chunk.count == (count < 10 ? 0 : min(count, 20)))
    }

    @Test(arguments: [Float(0), 0.001, -0.004, 0.005, -0.005, 0.006, -0.1, 1])
    func speechGate(level: Float) {
        #expect(TranscriptionManager.hasSpeech([level, -level]) == (abs(level) > 0.005))
    }

    @Test func noSpeech() {
        #expect(!TranscriptionManager.hasSpeech([]))
        #expect(!TranscriptionManager.hasSpeech([.nan]))
    }

    @Test(arguments: [("", ""), (" \n\t", ""), ("[BLANK_AUDIO]", ""), ("[inaudible]", ""),
                      ("(music)", ""), ("*laughs*", ""), (" hi [sound] there ", "hi there"),
                      ("A  B", "A B"), ("you you you", "you"), ("very, very", "very, very"),
                      ("Café 東京", "Café 東京"), ("v1.2.0, 42!", "v1.2.0, 42!")])
    func cleanup(input: String, expected: String) {
        #expect(TranscriptionManager.cleanTranscript(input) == expected)
    }
}

@MainActor struct DeviceTests {
    @Test(arguments: [false, true], [nil, UInt32(7)])
    func evaluationNeverSelectsMic(system: Bool, device: UInt32?) {
        #expect(CaptureRoute(system: system, device: device, evaluation: true) == .system)
    }

    @Test(arguments: [false, true], [nil, UInt32(7)])
    func normalRoutes(system: Bool, device: UInt32?) {
        let route = CaptureRoute(system: system, device: device, evaluation: false)
        if !system { #expect(route == .microphone) }
        else if device == nil { #expect(route == .system) }
        else { #expect(route == .combined) }
    }

    @Test func unplugAndReconnect() {
        let manager = AudioDeviceManager()
        let builtIn = AudioInputDevice(id: 1, name: "Built-in", uid: "one")
        let usb = AudioInputDevice(id: 2, name: "USB", uid: "two")
        manager.updateSelection(devices: [builtIn, usb], preferred: 2)
        #expect(manager.selectedDeviceName == "USB")
        manager.selectedDeviceID = 1
        manager.updateSelection(devices: [usb, builtIn], preferred: 2)
        #expect(manager.selectedDeviceID == 1)
        manager.updateSelection(devices: [usb], preferred: 1)
        #expect(manager.selectedDeviceID == 2)
        manager.updateSelection(devices: [], preferred: 2)
        #expect(manager.selectedDeviceID == nil)
        manager.updateSelection(devices: [builtIn], preferred: nil)
        #expect(manager.selectedDeviceID == 1)
    }

    @Test(arguments: [AVAuthorizationStatus.authorized, .denied, .restricted, .notDetermined], [true, false])
    func permission(status: AVAuthorizationStatus, response: Bool) async {
        var asked = false
        let result = await AppModel.microphoneAccess(status) { asked = true; return response }
        #expect(asked == (status == .notDetermined))
        #expect(result == (status == .authorized || (status == .notDetermined && response)))
    }

    @Test func noModelNoCapture() async {
        let manager = TranscriptionManager()
        #expect(manager.modelState == .notLoaded)
        do {
            try await manager.startSystemAudioCapture()
            Issue.record("Started without a model")
        } catch { #expect(error is TranscriptionManager.CaptureError) }
    }
}
