import Foundation
import Testing
@testable import SesStudyosuKit

@Test func setupMarksStepsInOrder() {
    var p = SetupProgress()
    p.apply(line: #"{"step":"uv","status":"skip","message":"uv hazır"}"#)
    p.apply(line: #"{"step":"python","status":"start","message":"Python 3.11 indiriliyor"}"#)
    #expect(p.states[.uv] == .done && p.states[.python] == .running && p.states[.deps] == .waiting)
    p.apply(line: #"{"step":"deps","status":"start","message":"Paketler indiriliyor"}"#)
    #expect(p.states[.python] == .done && p.states[.venv] == .done && p.states[.deps] == .running)
    p.apply(line: #"{"step":"deps","status":"log","message":"Downloaded torch"}"#)
    #expect(p.lastLog == "Downloaded torch")
    p.apply(line: #"{"step":"all","status":"done","message":"/rt/venv/bin/python"}"#)
    #expect(p.finished && p.pythonPath == "/rt/venv/bin/python")
    #expect(SetupStepID.allCases.allSatisfy { p.states[$0] == .done })
}

@Test func setupReportsError() {
    var p = SetupProgress()
    p.apply(line: #"{"step":"uv","status":"start","message":"Kurulum aracı indiriliyor"}"#)
    p.apply(line: #"{"step":"uv","status":"error","message":"uv indirilemedi. İnternet bağlantını kontrol et."}"#)
    #expect(p.error?.step == .uv)
    #expect(p.error?.message.hasPrefix("uv indirilemedi") == true)
    #expect(!p.finished)
}

@Test func setupSkipMeansInstalled() {
    var p = SetupProgress()
    p.apply(line: #"{"step":"all","status":"skip","message":"Çalışma ortamı güncel"}"#)
    p.apply(line: #"{"step":"all","status":"done","message":"/rt/venv/bin/python"}"#)
    #expect(p.skipped && p.finished)
}

@Test func formats() {
    #expect(Format.parts(done: 12, total: 144) == "12 / 144 parça")
    #expect(Format.position(83, of: 1445) == "1:23 / 24:05")
    #expect(Format.clock(3723) == "1:02:03")
    #expect(Format.size(3_200_000_000) == "3,2 GB")
    #expect(Format.size(640_000_000) == "640 MB")
    #expect(Format.download(1_234_000_000, of: 3_200_000_000) == "1,2 / 3,2 GB")
    #expect(Format.remaining(nil) == nil)
    #expect(Format.remaining(40) == "Kalan 40 sn")
    #expect(Format.remaining(180) == "Kalan yaklaşık 3 dk")
}

@Test func etaCountsOnlyFreshChunks() {
    var eta = ETA()
    let t0 = Date(timeIntervalSince1970: 0)
    let a = eta.update(done: 10, total: 20, now: t0)          // 10 came from the cache
    let b = eta.update(done: 12, total: 20, now: t0.addingTimeInterval(10))   // 5 s per chunk, 8 left
    #expect(a == nil)
    #expect(b == 40)
}

@Test func packageProgressFromUvOutput() {
    var p = SetupProgress()
    p.apply(line: #"{"step":"deps","status":"start","message":"Paketler indiriliyor"}"#)
    #expect(p.packages.fraction == nil)
    for l in ["Using Python 3.11.18 environment at: /rt/venv", "Resolved 4 packages in 4.57s",
              "Downloading torch (60.0MiB)", "Downloading scipy (20.0MiB)", " Downloaded scipy"] {
        p.apply(line: #"{"step":"deps","status":"log","message":"\#(l)"}"#)
    }
    #expect(p.packages.downloading == ["torch"])
    #expect(abs((p.packages.fraction ?? 0) - 0.225) < 0.001)     // 20 of 80 MiB = 25% of the 90% part
    #expect(p.packages.summary == "%22 · 21 MB / 84 MB")
    for l in [" Downloaded torch", "Prepared 4 packages in 2m", "Installed 4 packages in 3s", " + numpy==2.0", " + scipy==1.17"] {
        p.apply(line: #"{"step":"deps","status":"log","message":"\#(l)"}"#)
    }
    #expect(abs((p.packages.fraction ?? 0) - 0.95) < 0.001)
    #expect(p.packages.summary == "%95 · 2 / 4 paket kuruldu")
}

@Test func voiceRules() {
    #expect(VoiceRules.accepts(URL(fileURLWithPath: "/a/b.M4A")))
    #expect(VoiceRules.accepts(URL(fileURLWithPath: "/a/b.mp3")))
    #expect(!VoiceRules.accepts(URL(fileURLWithPath: "/a/b.txt")))
    #expect(!VoiceRules.canSaveRecording(seconds: 5.9))
    #expect(VoiceRules.canSaveRecording(seconds: 6))
    #expect(VoiceRules.suggestedName(for: URL(fileURLWithPath: "/x/benim_sesim-2026.m4a")) == "Benim sesim 2026")
    #expect(VoiceRules.meterLevel(db: -160) == 0)
    #expect(VoiceRules.meterLevel(db: 0) == 1)
    #expect(VoiceRules.meterLevel(db: -25) == 0.5)
}

@Test func transferRate() {
    var r = TransferRate(window: 6)
    let t0 = Date(timeIntervalSince1970: 0)
    #expect(r.update(bytes: 0, now: t0) == nil)
    let rate = r.update(bytes: 5_000_000, now: t0.addingTimeInterval(2))
    #expect(rate == 2_500_000)
    #expect(Format.speed(2_500_000) == "2,5 MB/sn")
    #expect(Format.speed(640_000) == "640 KB/sn")
    #expect(r.remaining(total: 10_000_000) == 2)
    // old samples fall out of the window
    _ = r.update(bytes: 6_000_000, now: t0.addingTimeInterval(10))
    let later = r.update(bytes: 7_000_000, now: t0.addingTimeInterval(11))
    #expect(later == 1_000_000)
    // a restart from zero starts over
    #expect(r.update(bytes: 100, now: t0.addingTimeInterval(12)) == nil)
}

@Test func generationSettings() {
    let s = GenerationSettings(json: ["exaggeration": 0.7, "seed": 42, "skip_headings": false, "pause_long": 1500])
    #expect(s.exaggeration == 0.7 && s.seed == 42 && !s.skipHeadings && s.pauseLong == 1500)
    #expect(s.cfg == 0.5 && s.maxChars == 280)
    #expect(GenerationSettings(json: .object(s.params)) == s)
    #expect(Format.stats(words: 3615, chunks: 144, minutes: 24.1) == "3615 kelime · 144 parça · yaklaşık 24,1 dk")
    #expect(Format.stats(words: 5, chunks: 1, minutes: 0.1) == "5 kelime · 1 parça · 1 dakikadan kısa")
    #expect(Format.imported(voices: 2, texts: 1, outputs: 5) == "2 ses, 1 metin, 5 üretim aktarıldı")
}

@Test func versionCompare() {
    #expect(Version.isNewer("2.10.0", than: "2.9.3"))
    #expect(!Version.isNewer("2.9.3", than: "2.10.0"))
    #expect(!Version.isNewer("1.0.0", than: "1.0.0"))
    #expect(Version.isNewer("1.0.1", than: "1.0"))
    #expect(!Version.isNewer("1.0", than: "1.0.0"))
    #expect(Version.isNewer("v0.2.0", than: "0.1.9"))
    #expect(Version.fromTag("v1.2.0") == "1.2.0")
}

@Test func historyDays() {
    let stamps = ["2026-12-04 20:10", "2026-12-04 09:00", "2026-12-03 21:10", "2025-11-30 08:00", ""]
    let groups = Days.group(stamps) { $0 }
    #expect(groups.map(\.key) == ["2026-12-04", "2026-12-03", "2025-11-30", ""])
    #expect(groups[0].items == ["2026-12-04 20:10", "2026-12-04 09:00"])
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "Europe/Istanbul")!
    let today = cal.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 23))!
    #expect(Days.title("2026-12-04", today: today, calendar: cal) == "Bugün")
    #expect(Days.title("2026-12-03", today: today, calendar: cal) == "Dün")
    #expect(Days.title("2026-12-01", today: today, calendar: cal) == "1 Aralık")
    #expect(Days.title("2025-11-30", today: today, calendar: cal) == "30 Kasım 2025")
    #expect(Days.title("", today: today, calendar: cal) == "Tarihi bilinmeyen")
    #expect(GenerationSettings(json: ["auto_merge": true]).autoMerge && !GenerationSettings().autoMerge)
}

@Test func releaseNotesShowTheTurkishPart() {
    #expect(ReleaseNotes.turkish("- Emotions\n- Windows\n\n## Türkçe\n\n- Duygular\n- Windows\n") == "- Duygular\n- Windows")
    #expect(ReleaseNotes.turkish("- Emotions\r\n## Türkçe\r\n- Duygular") == "- Duygular")
    #expect(ReleaseNotes.turkish(" - Duygular\n") == "- Duygular")
    #expect(ReleaseNotes.turkish("") == "")
}
