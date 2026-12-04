import AppKit
import AVFoundation
import Observation
import SesStudyosuKit

/// Records a reference from the microphone into a temporary WAV (S-009).
@Observable
final class Recorder {
    enum State: Equatable { case idle, asking, denied, recording, finished }

    private(set) var state: State = .idle
    private(set) var seconds: Double = 0
    /// 0...1 for the level meter.
    private(set) var level: Double = 0
    private(set) var file: URL?
    /// Called when a recording ends (by the button or at 40 seconds).
    var onFinished: () -> Void = {}

    private var recorder: AVAudioRecorder?
    private var timer: Timer?

    var canSave: Bool { state == .finished && VoiceRules.canSaveRecording(seconds: seconds) }

    /// Asks for the microphone the first time, then records.
    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            begin()
        case .notDetermined:
            state = .asking
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                Task { @MainActor in
                    if granted { self.begin() } else { self.state = .denied }
                }
            }
        default:
            state = .denied
        }
    }

    func stop() {
        guard state == .recording else { return }
        recorder?.stop()
        timer?.invalidate()
        level = 0
        state = .finished
        onFinished()
    }

    func reset() {
        recorder?.stop()
        timer?.invalidate()
        recorder = nil
        if let file { try? FileManager.default.removeItem(at: file) }
        file = nil
        seconds = 0
        level = 0
        state = .idle
    }

    /// Self-test only: acts as if the microphone produced `file` (no permission prompt).
    func simulateFinished(file url: URL, seconds s: Double) {
        reset()
        file = url
        seconds = s
        state = .finished
        onFinished()
    }

    static func openPrivacySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
    }

    private func begin() {
        reset()
        let url = FileManager.default.temporaryDirectory.appending(path: "ses-kayit-\(UUID().uuidString.prefix(8)).wav")
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 24_000, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
        ]
        guard let r = try? AVAudioRecorder(url: url, settings: settings) else { state = .denied; return }
        r.isMeteringEnabled = true
        guard r.record() else { state = .denied; return }
        recorder = r
        file = url
        state = .recording
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        guard let r = recorder, state == .recording else { return }
        r.updateMeters()
        seconds = r.currentTime
        level = VoiceRules.meterLevel(db: r.averagePower(forChannel: 0))
        // The engine keeps 40 s at most; stop there.
        if seconds >= VoiceRules.maxSeconds { stop() }
    }
}
