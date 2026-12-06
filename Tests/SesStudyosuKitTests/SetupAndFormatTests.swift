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
    #expect(Format.parts(done: 12, total: 144, lang: .tr) == "12 / 144 parça")
    #expect(Format.position(83, of: 1445) == "1:23 / 24:05")
    #expect(Format.clock(3723) == "1:02:03")
    #expect(Format.size(3_200_000_000, lang: .tr) == "3,2 GB")
    #expect(Format.size(640_000_000, lang: .tr) == "640 MB")
    #expect(Format.download(1_234_000_000, of: 3_200_000_000, lang: .tr) == "1,2 / 3,2 GB")
    #expect(Format.remaining(nil, lang: .tr) == nil)
    #expect(Format.remaining(40, lang: .tr) == "Kalan 40 sn")
    #expect(Format.remaining(180, lang: .tr) == "Kalan yaklaşık 3 dk")
    #expect(Format.remaining(3900, lang: .tr) == "Kalan yaklaşık 1 sa 5 dk")
    #expect(Format.percent(0.379, lang: .tr) == "%37")
    #expect(Format.decimal(0.65, digits: 2, lang: .tr) == "0,65")
    #expect(Format.decimal(1234.5, digits: 1, lang: .tr) == "1234,5")
    #expect(Format.seconds(24, lang: .tr) == "24 sn")
}

@Test func formatsInEnglish() {
    #expect(Format.parts(done: 12, total: 144, lang: .en) == "12 / 144 parts")
    #expect(Format.parts(done: 0, total: 1, lang: .en) == "0 / 1 part")
    #expect(Format.size(3_200_000_000, lang: .en) == "3.2 GB")
    #expect(Format.size(640_000_000, lang: .en) == "640 MB")
    #expect(Format.download(1_234_000_000, of: 3_200_000_000, lang: .en) == "1.2 / 3.2 GB")
    #expect(Format.remaining(nil, lang: .en) == nil)
    #expect(Format.remaining(40, lang: .en) == "40 s left")
    #expect(Format.remaining(180, lang: .en) == "About 3 min left")
    #expect(Format.remaining(3900, lang: .en) == "About 1 h 5 min left")
    #expect(Format.speed(2_500_000, lang: .en) == "2.5 MB/s")
    #expect(Format.speed(640_000, lang: .en) == "640 KB/s")
    #expect(Format.percent(0.379, lang: .en) == "37%")
    #expect(Format.decimal(0.65, digits: 2, lang: .en) == "0.65")
    #expect(Format.decimal(1234.5, digits: 1, lang: .en) == "1234.5")
    #expect(Format.seconds(24, lang: .en) == "24 s")
    #expect(Format.integer(1100, lang: .en) == "1,100" && Format.integer(1100, lang: .tr) == "1.100" && Format.integer(280, lang: .en) == "280")
    #expect(Format.stats(words: 3615, chunks: 144, minutes: 24.1, lang: .en) == "3615 words · 144 parts · about 24.1 min")
    #expect(Format.stats(words: 1, chunks: 1, minutes: 0.1, lang: .en) == "1 word · 1 part · less than 1 minute")
    #expect(Format.words(63, lang: .en) == "63 words" && Format.words(63, lang: .tr) == "63 kelime")
    #expect(Format.generations(1, lang: .en) == "1 generation" && Format.generations(3, lang: .en) == "3 generations")
    #expect(Format.generations(3, lang: .tr) == "3 üretim")
    #expect(Format.imported(voices: 2, texts: 1, outputs: 5, lang: .en) == "2 voices, 1 text, 5 generations imported")
    #expect(Format.imported(voices: 0, texts: 0, outputs: 0, lang: .en) == "Found nothing new to import.")
    #expect(Format.imported(voices: 0, texts: 0, outputs: 0, lang: .tr) == "Aktarılacak yeni bir şey bulunamadı.")
}

@Test func languageHelper() {
    #expect(Language.en.pick("Save", "Kaydet") == "Save" && Language.tr.pick("Save", "Kaydet") == "Kaydet")
    #expect(Language.en.name == "English" && Language.tr.name == "Türkçe")
    // APP_LANG wins, then the stored choice, then English
    #expect(Language.resolve(env: nil, stored: nil) == .en)
    #expect(Language.resolve(env: nil, stored: "tr") == .tr)
    #expect(Language.resolve(env: "en", stored: "tr") == .en)
    #expect(Language.resolve(env: "TR", stored: nil) == .tr)
    #expect(Language.resolve(env: "", stored: "tr") == .tr)
    #expect(Language.resolve(env: "de", stored: "xx") == .en)
    #expect(Language.parse("tr_TR") == .tr && Language.parse(" en ") == .en && Language.parse("") == nil && Language.parse(nil) == nil)
    // A store of its own: the shared one belongs to the other tests, which run at the same time
    let store = LanguageStore(.en)
    #expect(store.current.pick("Generate", "Seslendir") == "Generate")
    store.current = .tr
    #expect(store.current.pick("Generate", "Seslendir") == "Seslendir")
    store.current = .en
    #expect(store.current == .en)
    // L reads the shared store
    #expect(L("Generate", "Seslendir") == Language.current.pick("Generate", "Seslendir"))
}

@Test func languageChangeIsObserved() async {
    let store = LanguageStore(.en)
    await confirmation { changed in
        withObservationTracking { _ = store.current } onChange: { changed() }
        store.current = .tr
    }
    #expect(store.current == .tr)
}

@Test func projectNameWithNoName() {
    #expect(ProjectName.standard(.en) == "Voiceover" && ProjectName.standard(.tr) == "Seslendirme")
    for name in ["", "  ", "Seslendirme", "seslendirme", "Voiceover", " voiceover "] {
        #expect(ProjectName.isStandard(name), "\(name)")
        #expect(ProjectName.forEngine(name) == "")
    }
    #expect(!ProjectName.isStandard("Bölüm 1") && ProjectName.forEngine("Bölüm 1") == "Bölüm 1")
}

@Test func setupStepNames() {
    #expect(SetupStepID.allCases.map { $0.title(.tr) } == ["Kurulum aracı", "Python", "Çalışma ortamı", "Paketler", "Doğrulama"])
    #expect(SetupStepID.allCases.map { $0.title(.en) } == ["Installer", "Python", "Environment", "Packages", "Check"])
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
    #expect(p.packages.summary(.tr) == "%22 · 21 MB / 84 MB")
    #expect(p.packages.summary(.en) == "22% · 21 MB / 84 MB")
    for l in [" Downloaded torch", "Prepared 4 packages in 2m", "Installed 4 packages in 3s", " + numpy==2.0", " + scipy==1.17"] {
        p.apply(line: #"{"step":"deps","status":"log","message":"\#(l)"}"#)
    }
    #expect(abs((p.packages.fraction ?? 0) - 0.95) < 0.001)
    #expect(p.packages.summary(.tr) == "%95 · 2 / 4 paket kuruldu")
    #expect(p.packages.summary(.en) == "95% · 2 / 4 packages installed")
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
    #expect(Format.speed(2_500_000, lang: .tr) == "2,5 MB/sn")
    #expect(Format.speed(640_000, lang: .tr) == "640 KB/sn")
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
    #expect(Format.stats(words: 3615, chunks: 144, minutes: 24.1, lang: .tr) == "3615 kelime · 144 parça · yaklaşık 24,1 dk")
    #expect(Format.stats(words: 5, chunks: 1, minutes: 0.1, lang: .tr) == "5 kelime · 1 parça · 1 dakikadan kısa")
    #expect(Format.imported(voices: 2, texts: 1, outputs: 5, lang: .tr) == "2 ses, 1 metin, 5 üretim aktarıldı")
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
    #expect(Days.title("2026-12-04", today: today, calendar: cal, lang: .tr) == "Bugün")
    #expect(Days.title("2026-12-03", today: today, calendar: cal, lang: .tr) == "Dün")
    #expect(Days.title("2026-12-01", today: today, calendar: cal, lang: .tr) == "1 Aralık")
    #expect(Days.title("2025-11-30", today: today, calendar: cal, lang: .tr) == "30 Kasım 2025")
    #expect(Days.title("", today: today, calendar: cal, lang: .tr) == "Tarihi bilinmeyen")
    #expect(Days.title("2026-12-04", today: today, calendar: cal, lang: .en) == "Today")
    #expect(Days.title("2026-12-03", today: today, calendar: cal, lang: .en) == "Yesterday")
    #expect(Days.title("2026-12-01", today: today, calendar: cal, lang: .en) == "December 1")
    #expect(Days.title("2025-11-30", today: today, calendar: cal, lang: .en) == "November 30, 2025")
    #expect(Days.title("", today: today, calendar: cal, lang: .en) == "Unknown date")
    #expect(Days.title("bozuk", today: today, calendar: cal, lang: .en) == "bozuk")
    #expect(GenerationSettings(json: ["auto_merge": true]).autoMerge && !GenerationSettings().autoMerge)
}

@Test func releaseNotesFollowTheLanguage() {
    let body = "- Emotions\n- Windows\n\n## Türkçe\n\n- Duygular\n- Windows\n"
    #expect(ReleaseNotes.text(body, lang: .en) == "- Emotions\n- Windows")
    #expect(ReleaseNotes.text(body, lang: .tr) == "- Duygular\n- Windows")
    #expect(ReleaseNotes.english("- Emotions\r\n## Türkçe\r\n- Duygular") == "- Emotions")
    #expect(ReleaseNotes.text(" - Only one list\n", lang: .en) == "- Only one list")
    #expect(ReleaseNotes.text("", lang: .en) == "")
}

@Test func releaseNotesShowTheTurkishPart() {
    #expect(ReleaseNotes.turkish("- Emotions\n- Windows\n\n## Türkçe\n\n- Duygular\n- Windows\n") == "- Duygular\n- Windows")
    #expect(ReleaseNotes.turkish("- Emotions\r\n## Türkçe\r\n- Duygular") == "- Duygular")
    #expect(ReleaseNotes.turkish(" - Duygular\n") == "- Duygular")
    #expect(ReleaseNotes.turkish("") == "")
}
