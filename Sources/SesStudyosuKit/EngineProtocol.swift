import Foundation

/// One line from the engine's stdout (docs/ENGINE.md).
public enum EngineMessage: Sendable, Equatable {
    case response(id: Int, result: JSON)
    case failure(id: Int, error: EngineError)
    case event(name: String, body: JSON)

    /// Parses one stdout line. nil for anything that is not a protocol message.
    public static func parse(_ line: String) -> EngineMessage? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{"), let data = trimmed.data(using: .utf8),
              let json = try? JSONDecoder().decode(JSON.self, from: data) else { return nil }
        if let name = json["event"]?.string { return .event(name: name, body: json) }
        guard let id = json["id"]?.int else { return nil }
        if let err = json["error"] {
            return .failure(id: id, error: EngineError(message: err["message"]?.string ?? L("Unknown error", "Bilinmeyen hata"),
                                                       kind: err["kind"]?.string ?? "internal"))
        }
        return .response(id: id, result: json["result"] ?? .null)
    }

    /// The request line the engine reads on stdin.
    public static func request(id: Int, method: String, params: [String: JSON] = [:]) -> String {
        JSON.object(["id": .number(Double(id)), "method": .string(method), "params": .object(params)]).line
    }
}

/// An error the engine reported, or one the client made up (engine gone).
public struct EngineError: Error, Sendable, Equatable, LocalizedError {
    public let message: String
    /// "user": show the message as is (the engine writes it in the app's language). "internal": unexpected.
    public let kind: String

    public init(message: String, kind: String) {
        self.message = message
        self.kind = kind
    }

    public var isUser: Bool { kind == "user" }
    public var errorDescription: String? { message }

    public static var engineStopped: EngineError {
        EngineError(message: L("The voice engine stopped.", "Ses motoru kapandı."), kind: "internal")
    }
}

/// Matches responses to pending calls by id. Everything else is an event.
/// Not thread safe: the owner calls it from one queue.
public struct ResponseRouter<Pending> {
    private var pending: [Int: Pending] = [:]
    private var nextID = 0

    public init() {}

    /// Reserves the next request id for a call.
    public mutating func register(_ handler: Pending) -> Int {
        nextID += 1
        pending[nextID] = handler
        return nextID
    }

    public enum Routed {
        case reply(Pending, Result<JSON, EngineError>)
        case event(name: String, body: JSON)
        case unknown
    }

    public mutating func route(_ message: EngineMessage) -> Routed {
        switch message {
        case .event(let name, let body):
            return .event(name: name, body: body)
        case .response(let id, let result):
            guard let h = pending.removeValue(forKey: id) else { return .unknown }
            return .reply(h, .success(result))
        case .failure(let id, let error):
            guard let h = pending.removeValue(forKey: id) else { return .unknown }
            return .reply(h, .failure(error))
        }
    }

    /// Takes every pending call out, for failing them when the engine dies.
    public mutating func drain() -> [Pending] {
        defer { pending.removeAll() }
        return pending.keys.sorted().compactMap { pending[$0] }
    }

    public var pendingCount: Int { pending.count }
}

/// Splits a byte stream into lines. Keeps a partial last line for the next chunk.
public struct LineBuffer {
    private var buffer = Data()

    public init() {}

    public mutating func append(_ data: Data) -> [String] {
        buffer.append(data)
        var lines: [String] = []
        while let nl = buffer.firstIndex(of: 0x0A) {
            let lineData = buffer[buffer.startIndex..<nl]
            lines.append(String(decoding: lineData, as: UTF8.self))
            buffer.removeSubrange(buffer.startIndex...nl)
        }
        return lines
    }
}

/// The engine may die once and be restarted; a second death is an error the user sees.
public struct RestartPolicy: Sendable {
    public private(set) var restarts = 0
    public let limit: Int

    public init(limit: Int = 1) { self.limit = limit }

    /// Call when the process died unexpectedly. True: start it again.
    public mutating func shouldRestart() -> Bool {
        guard restarts < limit else { return false }
        restarts += 1
        return true
    }
}
