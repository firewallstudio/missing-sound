import AVFoundation
import Observation

/// Plays one finished generation (S-006).
@Observable
final class Player {
    private(set) var entry: Entry?
    private(set) var isPlaying = false
    var current: Double = 0
    private(set) var duration: Double = 0

    private var audio: AVAudioPlayer?
    private var timer: Timer?

    func load(_ entry: Entry) {
        stop()
        self.entry = entry
        current = 0
        duration = entry.seconds
        audio = try? AVAudioPlayer(contentsOf: URL(fileURLWithPath: entry.path))
        audio?.prepareToPlay()
        if let d = audio?.duration, d > 0 { duration = d }
    }

    /// Shows an entry without a file behind it (snapshots).
    func preview(_ entry: Entry, at time: Double) {
        stop()
        self.entry = entry
        duration = entry.seconds
        current = time
    }

    func toggle() {
        guard let audio else { return }
        if audio.isPlaying {
            audio.pause()
            isPlaying = false
            timer?.invalidate()
        } else {
            if audio.currentTime >= audio.duration - 0.05 { audio.currentTime = 0 }
            audio.play()
            isPlaying = true
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
        }
    }

    func seek(to time: Double) {
        current = max(0, min(time, duration))
        audio?.currentTime = current
    }

    func clear() {
        stop()
        audio = nil
        entry = nil
        current = 0
        duration = 0
    }

    func stop() {
        audio?.stop()
        timer?.invalidate()
        isPlaying = false
    }

    private func tick() {
        guard let audio else { return }
        current = audio.currentTime
        if !audio.isPlaying {
            isPlaying = false
            timer?.invalidate()
            if current < 0.05 { current = duration }
        }
    }
}
