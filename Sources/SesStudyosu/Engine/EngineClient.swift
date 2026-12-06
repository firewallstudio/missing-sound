import Foundation
import SesStudyosuKit

/// Runs the Python voice engine and talks to it over stdin/stdout, one JSON
/// object per line (docs/ENGINE.md). Calls are async and matched by id;
/// events arrive through `onEvent` on the main actor.
///
/// If the process dies on its own, the client starts it once more. A second
/// death calls `onFailure`, and the app shows the error.
final class EngineClient {
    typealias Reply = CheckedContinuation<JSON, Error>

    var onEvent: (String, JSON) -> Void = { _, _ in }
    var onFailure: (String) -> Void = { _ in }
    /// Called after a restart's ready event, so the app can reload its lists.
    var onRestart: () -> Void = {}

    private(set) var ready = false
    private var process: Process?
    private var stdin: FileHandle?
    private var router = ResponseRouter<Reply>()
    private var lines = LineBuffer()
    private var policy = RestartPolicy()
    private var stopping = false
    private var readyWaiters: [CheckedContinuation<Void, Error>] = []
    private let python: URL
    private let engineDir: URL
    private let environment: [String: String]

    init(python: URL = Paths.python, engineDir: URL = Paths.engine, extraEnv: [String: String] = [:]) {
        self.python = python
        self.engineDir = engineDir
        var env = ProcessInfo.processInfo.environment
        env["SES_KLASOR"] = Paths.data.path
        env["HF_HOME"] = Paths.models.path
        env["PYTHONUNBUFFERED"] = "1"
        env["PYTHONIOENCODING"] = "utf-8"
        for (k, v) in extraEnv { env[k] = v }
        environment = env
    }

    var pid: Int32? { process?.processIdentifier }

    /// Starts the process and waits for its `ready` event.
    func start() async throws {
        try launch()
        try await waitReady()
    }

    private func launch() throws {
        ready = false
        let p = Process()
        p.executableURL = python
        p.arguments = ["-m", "ses_engine", "serve"]
        p.currentDirectoryURL = engineDir
        // The engine writes its messages, language names and model names in the app's language.
        // Read at every start, so a restart after a crash follows a change made in Settings.
        var env = environment
        env["SES_LANG"] = Language.current.rawValue
        p.environment = env
        let input = Pipe(), output = Pipe()
        p.standardInput = input
        p.standardOutput = output
        // stderr goes to the log file: library output and tracebacks
        FileManager.default.createFile(atPath: Paths.log.path, contents: nil)
        let log = try FileHandle(forWritingTo: Paths.log)
        log.seekToEndOfFile()
        p.standardError = log

        lines = LineBuffer()
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            Task { @MainActor in self?.received(data) }
        }
        p.terminationHandler = { [weak self] proc in
            let code = proc.terminationStatus
            Task { @MainActor in self?.terminated(proc, code: code) }
        }
        try p.run()
        process = p
        stdin = input.fileHandleForWriting
    }

    private func waitReady() async throws {
        if ready { return }
        try await withCheckedThrowingContinuation { readyWaiters.append($0) }
    }

    /// Sends one request and waits for its reply. Throws `EngineError`.
    @discardableResult
    func call(_ method: String, _ params: [String: JSON] = [:]) async throws -> JSON {
        guard let stdin, process?.isRunning == true else { throw EngineError.engineStopped }
        return try await withCheckedThrowingContinuation { cont in
            let id = router.register(cont)
            let line = EngineMessage.request(id: id, method: method, params: params) + "\n"
            do {
                try stdin.write(contentsOf: Data(line.utf8))
            } catch {
                // The process is going away; terminated() fails the pending call.
            }
        }
    }

    /// Asks the engine to stop and waits up to `timeout` seconds for it to exit.
    func shutdown(timeout: TimeInterval = 5) {
        stopping = true
        guard let p = process, p.isRunning else { return }
        let line = EngineMessage.request(id: 999_999, method: "shutdown") + "\n"
        try? stdin?.write(contentsOf: Data(line.utf8))
        try? stdin?.close()
        let deadline = Date.now.addingTimeInterval(timeout)
        while p.isRunning && Date.now < deadline { usleep(50_000) }
        if p.isRunning { p.terminate() }
    }

    private func received(_ data: Data) {
        guard !data.isEmpty else { return }
        for line in lines.append(data) {
            guard let msg = EngineMessage.parse(line) else { continue }
            switch router.route(msg) {
            case .reply(let cont, .success(let value)):
                cont.resume(returning: value)
            case .reply(let cont, .failure(let error)):
                cont.resume(throwing: error)
            case .event(let name, let body):
                if name == "ready" {
                    ready = true
                    let waiters = readyWaiters
                    readyWaiters.removeAll()
                    waiters.forEach { $0.resume() }
                }
                onEvent(name, body)
            case .unknown:
                break
            }
        }
    }

    private func terminated(_ proc: Process, code: Int32) {
        guard proc === process else { return }
        ready = false
        process = nil
        stdin = nil
        for cont in router.drain() { cont.resume(throwing: EngineError.engineStopped) }
        let waiters = readyWaiters
        readyWaiters.removeAll()
        if stopping {
            waiters.forEach { $0.resume(throwing: EngineError.engineStopped) }
            return
        }
        onEvent("engine.exited", ["code": .number(Double(code))])
        if policy.shouldRestart() {
            do {
                try launch()
                readyWaiters = waiters
                Task { @MainActor in
                    try? await self.waitReady()
                    self.onRestart()
                }
                return
            } catch {}
        }
        waiters.forEach { $0.resume(throwing: EngineError.engineStopped) }
        onFailure(L("The voice engine stopped unexpectedly twice (exit code \(code)). Details: \(Paths.log.path)", "Ses motoru iki kez beklenmedik biçimde kapandı (çıkış kodu \(code)). Ayrıntılar: \(Paths.log.path)"))
    }
}
