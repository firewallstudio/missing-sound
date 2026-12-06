import Foundation
import SesStudyosuKit

/// Runs engine/bootstrap.sh and reports its progress line by line (S-002).
/// Safe to run on every launch: an installed runtime answers "skip" in seconds.
final class BootstrapRunner {
    private var process: Process?
    private var buffer = LineBuffer()
    private var progress = SetupProgress()
    private var update: (SetupProgress) -> Void = { _ in }
    private var finish: CheckedContinuation<SetupProgress, Never>?

    /// Runs the script; `update` gets the progress after every chunk of output.
    /// Returns the final progress (check `.finished` and `.error`).
    func run(update: @escaping (SetupProgress) -> Void) async -> SetupProgress {
        let script = Paths.engine.appending(path: "bootstrap.sh")
        try? FileManager.default.createDirectory(at: Paths.runtime, withIntermediateDirectories: true)
        buffer = LineBuffer()
        progress = SetupProgress()
        self.update = update

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [script.path, Paths.runtime.path, Paths.engine.path]
        // The script writes its step messages in the app's language.
        var env = ProcessInfo.processInfo.environment
        env["SES_LANG"] = Language.current.rawValue
        p.environment = env
        let out = Pipe()
        p.standardOutput = out
        p.standardError = out
        out.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            Task { @MainActor in self?.received(data) }
        }
        p.terminationHandler = { [weak self] proc in
            let code = proc.terminationStatus
            Task { @MainActor in self?.ended(code: code, pipe: out) }
        }
        process = p
        return await withCheckedContinuation { cont in
            finish = cont
            do {
                try p.run()
            } catch {
                p.terminationHandler = nil
                out.fileHandleForReading.readabilityHandler = nil
                fail(.uv, L("The setup script could not start.", "Kurulum betiği başlatılamadı."))
                complete()
            }
        }
    }

    func cancel() { process?.terminate() }

    private func received(_ data: Data) {
        guard !data.isEmpty else { return }
        for line in buffer.append(data) { progress.apply(line: line) }
        update(progress)
    }

    private func ended(code: Int32, pipe: Pipe) {
        pipe.fileHandleForReading.readabilityHandler = nil
        if let rest = try? pipe.fileHandleForReading.readToEnd() { received(rest) }
        received(Data("\n".utf8))
        if code != 0 && progress.error == nil {
            fail(.verify, L("The setup script stopped with code \(code).", "Kurulum betiği \(code) koduyla durdu."))
        }
        complete()
    }

    /// An error the app itself reports, in the shape of a bootstrap line.
    private func fail(_ step: SetupStepID, _ message: String) {
        progress.apply(line: JSON.object(["step": .string(step.rawValue), "status": "error", "message": .string(message)]).line)
    }

    private func complete() {
        update(progress)
        finish?.resume(returning: progress)
        finish = nil
        process = nil
    }
}
