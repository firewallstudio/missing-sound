import AppKit
import SesStudyosuKit

/// Parçalar: a text's parts before they are merged (S-024).
/// The user listens to each part, fixes the text of a bad one, regenerates it, then merges.
extension AppModel {
    var work: Work? { works.first { $0.id == workID } }

    /// "Birleştir" needs every part ready and no generation running.
    var canMerge: Bool {
        guard let w = work, phase == .ready, !isBusy, !merging else { return false }
        return w.total > 0 && w.ready == w.total
    }

    /// Parts that have no audio yet (waiting, failed, or edited).
    var missingParts: [Part] { parts.filter { $0.status != .ready } }
    var canGenerateMissing: Bool { phase == .ready && !isBusy && !missingParts.isEmpty }

    func reloadWorks() async {
        guard let r = try? await engine?.call("works.list") else { return }
        works = (r.array ?? []).compactMap(Work.init)
        if workID == nil || !works.contains(where: { $0.id == workID }) {
            await openWork(works.first?.id)
        }
    }

    /// Shows a work's parts. Unsaved edits of the previous work are dropped.
    func openWork(_ id: String?) async {
        workID = id
        drafts = [:]
        guard let id, let r = try? await engine?.call("works.get", ["id": .string(id)]) else {
            parts = []
            return
        }
        guard workID == id else { return }
        parts = (r["parts"]?.array ?? []).compactMap(Part.init)
        if let w = Work(r), let i = works.firstIndex(where: { $0.id == id }) { works[i] = w }
    }

    /// The text in the row's field: the edit in progress, or the part's text.
    func draft(for part: Part) -> String { drafts[part.index] ?? part.text }

    func isEdited(_ part: Part) -> Bool {
        guard let d = drafts[part.index] else { return false }
        return d.trimmingCharacters(in: .whitespacesAndNewlines) != part.text
    }

    /// Saves an edited text: the part's old audio is removed and it waits to be generated.
    @discardableResult
    func saveDraft(_ part: Part) async -> Bool {
        guard isEdited(part), let id = workID, let engine else { return true }
        do {
            let r = try await engine.call("works.set_text", ["id": .string(id), "index": .number(Double(part.index)),
                                                             "text": .string(drafts[part.index] ?? part.text)])
            if player.entry?.file == partFile(part) { player.clear() }
            drafts[part.index] = nil
            if let p = Part(r), let i = parts.firstIndex(where: { $0.index == p.index }) { parts[i] = p }
            await refreshWorkSummary()
            return true
        } catch {
            alert = message(for: error)
            return false
        }
    }

    /// "Yeniden üret" on one part: saves its edit first, then generates it again (ignores the cache).
    func regenerate(_ part: Part) {
        Task {
            guard await saveDraft(part) else { return }
            startParts([part.index])
        }
    }

    /// "Eksikleri üret": saves every edit, then generates all parts without audio.
    func generateMissing() {
        Task {
            for p in parts where isEdited(p) {
                guard await saveDraft(p) else { return }
            }
            guard !missingParts.isEmpty else { return }
            startParts([])
        }
    }

    // MARK: Split first, choose emotions, then generate (S-028)

    /// "Parçalara böl": the text becomes a work with no audio yet, opened on Parçalar.
    func split() {
        guard canGenerate, let engine else { return }
        Task {
            do {
                let r = try await engine.call("works.create", jobParams)
                await refreshWorkSummary()
                await openWork(r["id"]?.string)
                page = .parts
                lastNote = workStyles.isEmpty
                    ? L("Split into parts, nothing generated yet. Fix the texts, then press Generate. To choose emotions, add an emotion recording under the voice in My Voices.", "Parçalara bölündü, henüz üretilmedi. Metinleri düzelt, sonra Üret'e bas. Duygu seçmek için Seslerim'de sesin altına duygu kaydı ekle.")
                    : L("Split into parts, nothing generated yet. Choose each part's emotion, then press Generate.", "Parçalara bölündü, henüz üretilmedi. Her parçanın duygusunu seç, sonra Üret'e bas.")
            } catch {
                alert = message(for: error)
            }
        }
    }

    /// The emotions of the open work's voice.
    var workStyles: [VoiceStyle] {
        guard let slug = work?.voiceSlug, !slug.isEmpty else { return [] }
        return voices.first { $0.slug == slug }?.styles ?? []
    }

    /// "Ana ses" or the emotion's name; a deleted emotion reads with the main recording.
    func styleName(_ part: Part) -> String {
        workStyles.first { $0.key == part.style }?.name ?? L("Main voice", "Ana ses")
    }

    /// Chooses the emotion a part is read with; its old audio is removed and it waits to be generated.
    func setStyle(_ part: Part, _ key: String) {
        guard key != part.style, let id = workID, let engine, !isGenerating else { return }
        Task {
            do {
                let r = try await engine.call("works.set_style", ["id": .string(id), "index": .number(Double(part.index)),
                                                                  "style": .string(key)])
                if player.entry?.file == partFile(part) { player.clear() }
                if let p = Part(r), let i = parts.firstIndex(where: { $0.index == p.index }) { parts[i] = p }
                await refreshWorkSummary()
            } catch {
                alert = message(for: error)
            }
        }
    }

    func startParts(_ indexes: [Int]) {
        guard let engine, let id = workID, phase == .ready, !isBusy else { return }
        // A work split before its model was downloaded: ask for the model first
        if let kind = work?.model, let m = models.first(where: { $0.kind == kind }), !m.downloaded {
            download = Download(kind: kind, name: m.name, downloaded: m.bytesOnDisk, total: m.approxBytes, thenGenerate: false, thenParts: indexes)
            return
        }
        lastNote = ""
        eta.reset()
        generation = Generation(line: L("Starting…", "Başlatılıyor…"), work: id, parts: indexes.isEmpty ? missingParts.map(\.index) : indexes)
        Task {
            do {
                let r = try await engine.call("generate.start", ["work": .string(id), "parts": .array(indexes.map { .number(Double($0)) })])
                generation?.job = r["job"]?.string ?? ""
            } catch {
                generation = nil
                alert = message(for: error)
            }
        }
    }

    /// The part being generated right now, for the row's spinner.
    func isGenerating(_ part: Part) -> Bool {
        guard let g = generation, g.work == workID, !g.parts.isEmpty, g.done < g.parts.count else { return false }
        return g.parts[g.done] == part.index
    }

    /// "Birleştir": one WAV from all parts, added to Geçmiş and opened there.
    func merge() {
        guard canMerge, let id = workID, let engine else { return }
        merging = true
        Task {
            defer { merging = false }
            do {
                let r = try await engine.call("works.merge", ["id": .string(id)])
                await reloadHistory()
                await refreshWorkSummary()
                if let entry = Entry(r) { show(entry) }
            } catch {
                alert = message(for: error)
            }
        }
    }

    /// A finished output: first in Geçmiş, selected, loaded in the player.
    func show(_ entry: Entry) {
        history.removeAll { $0.file == entry.file }
        history.insert(entry, at: 0)
        collapsedDays.remove(String(entry.created.prefix(10)))
        selectedEntry = entry.file
        player.load(entry)
        page = .history
        lastNote = L("Done: \(entry.title), \(Format.clock(entry.seconds))", "Bitti: \(entry.title), \(Format.clock(entry.seconds))")
    }

    /// Runs after "Sil" is confirmed.
    func removeWork(_ w: Work) async {
        workToRemove = nil
        if player.entry?.file.hasPrefix("part:") == true { player.clear() }
        do {
            try await engine?.call("works.remove", ["id": .string(w.id)])
            if workID == w.id { workID = nil }
            await reloadWorks()
        } catch {
            alert = message(for: error)
        }
    }

    // MARK: Listening to a part

    func partFile(_ part: Part) -> String { "part:\(part.path)" }

    func isPlaying(_ part: Part) -> Bool { player.entry?.file == partFile(part) && player.isPlaying }

    /// Plays or pauses one part in the player bar.
    func play(_ part: Part) {
        guard part.status == .ready else { return }
        if player.entry?.file != partFile(part) {
            let w = work
            player.load(Entry(file: partFile(part), path: part.path, project: L("Part \(part.index + 1) · \(w?.title ?? "")", "Parça \(part.index + 1) · \(w?.title ?? "")"),
                              voice: w?.voice ?? "", lang: w?.lang ?? "", model: "", seconds: part.seconds, words: 0, created: ""))
        }
        player.toggle()
    }

    // MARK: Engine events

    func refreshWorkSummary() async {
        guard let r = try? await engine?.call("works.list") else { return }
        works = (r.array ?? []).compactMap(Work.init)
    }

    /// generate.work: the engine created (or reopened) the work this run writes to.
    func generationOpened(work id: String) {
        generation?.work = id
        Task {
            await refreshWorkSummary()
            await openWork(id)
            if generation?.work == id, generation?.parts.isEmpty == true { generation?.parts = parts.map(\.index) }
        }
    }

    /// generate.part: one part got its audio (or its error).
    func partFinished(work id: String, _ part: Part) {
        guard id == workID else { return }
        if let i = parts.firstIndex(where: { $0.index == part.index }) {
            if drafts[part.index] == parts[i].text { drafts[part.index] = nil }
            parts[i] = part
        }
        if let i = works.firstIndex(where: { $0.id == id }) {
            works[i].ready = parts.filter { $0.status == .ready }.count
            works[i].failed = parts.filter { $0.status == .failed }.count
            works[i].seconds = parts.reduce(0) { $0 + $1.seconds }
            works[i].merged = ""
        }
    }
}
