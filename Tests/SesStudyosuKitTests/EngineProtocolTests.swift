import Foundation
import Testing
@testable import SesStudyosuKit

@Test func parsesResponseErrorAndEvent() {
    #expect(EngineMessage.parse(#"{"id": 7, "result": [1, 2]}"#) == .response(id: 7, result: [1, 2]))
    #expect(EngineMessage.parse(#"{"id": 3, "error": {"message": "Sese bir isim ver.", "kind": "user"}}"#)
        == .failure(id: 3, error: EngineError(message: "Sese bir isim ver.", kind: "user")))
    let ev = EngineMessage.parse(#"{"event": "generate.progress", "job": "a1", "done": 3, "total": 144}"#)
    guard case .event(let name, let body) = ev else { Issue.record("not an event"); return }
    #expect(name == "generate.progress")
    #expect(body["done"]?.int == 3 && body["total"]?.int == 144)
    #expect(EngineMessage.parse("Loading model...") == nil)
    #expect(EngineMessage.parse("") == nil)
}

@Test func encodesRequestAsOneLine() throws {
    let line = EngineMessage.request(id: 7, method: "voices.add", params: ["name": "Ben", "seed": 0])
    #expect(!line.contains("\n"))
    let back = try JSONDecoder().decode(JSON.self, from: Data(line.utf8))
    #expect(back["id"]?.int == 7 && back["method"]?.string == "voices.add")
    #expect(back["params"]?["name"]?.string == "Ben" && back["params"]?["seed"]?.int == 0)
    #expect(line.contains(#""seed":0"#))   // integers stay integers
}

@Test func routerMatchesRepliesByIdAndPassesEventsThrough() {
    var router = ResponseRouter<String>()
    let a = router.register("a")
    let b = router.register("b")
    #expect(a != b)
    // replies may come out of order
    guard case .reply(let hb, .success(let rb)) = router.route(.response(id: b, result: "B")) else { Issue.record("b"); return }
    #expect(hb == "b" && rb == "B")
    guard case .event(let name, _) = router.route(.event(name: "ready", body: [:])) else { Issue.record("event"); return }
    #expect(name == "ready")
    guard case .reply(let ha, .failure(let ea)) = router.route(.failure(id: a, error: EngineError(message: "x", kind: "user"))) else { Issue.record("a"); return }
    #expect(ha == "a" && ea.isUser)
    guard case .unknown = router.route(.response(id: a, result: .null)) else { Issue.record("dup"); return }
    #expect(router.pendingCount == 0)
}

@Test func routerDrainsPendingCallsWhenEngineDies() {
    var router = ResponseRouter<Int>()
    _ = router.register(1); _ = router.register(2)
    let drained = router.drain()
    #expect(drained == [1, 2])
    #expect(router.pendingCount == 0)
}

@Test func lineBufferKeepsPartialLines() {
    var buf = LineBuffer()
    let first = buf.append(Data(#"{"a":1}"#.utf8) + Data("\n{\"b\"".utf8))
    let second = buf.append(Data(":2}\n".utf8))
    let third = buf.append(Data("ı\n".utf8))
    #expect(first == [#"{"a":1}"#])
    #expect(second == [#"{"b":2}"#])
    #expect(third == ["ı"])
}

@Test func restartsOnceThenGivesUp() {
    var p = RestartPolicy()
    let first = p.shouldRestart(), second = p.shouldRestart()
    #expect(first)
    #expect(!second)
}
