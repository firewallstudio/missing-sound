import AppKit
import SesStudyosuKit

/// Geçmiş, saved texts, text statistics (M3) and settings, import (M4).
extension AppModel {
    // MARK: History (S-011 – S-014)

    var selected: Entry? { history.first { $0.file == selectedEntry } }

    func select(_ e: Entry) {
        selectedEntry = e.file
        if player.entry?.file != e.file { player.load(e) }
    }

    func reveal(_ e: Entry) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: e.path)])
    }

    /// "Metnini aç": the text and project go back to Seslendir (S-013).
    func openText(of e: Entry) async {
        guard !e.textPath.isEmpty, let engine else { return }
        do {
            let r = try await engine.call("history.text", ["file": .string(e.file)])
            text = r["text"]?.string ?? ""
            project = e.project
            if !e.voiceSlug.isEmpty, voices.contains(where: { $0.slug == e.voiceSlug }) { voiceSlug = e.voiceSlug }
            if languages.contains(where: { $0.id == e.lang }) { lang = e.lang }
            textNote = L("Opened the text of “\(e.title)”.", "“\(e.title)” metni açıldı.")
            page = .generate
        } catch {
            alert = message(for: error)
        }
    }

    /// Runs after "Sil" is confirmed (S-014). A playing entry stops first.
    func removeEntry(_ e: Entry) async {
        entryToRemove = nil
        if player.entry?.file == e.file { player.clear() }
        do {
            try await engine?.call("history.remove", ["file": .string(e.file)])
            if selectedEntry == e.file { selectedEntry = nil }
            await reloadHistory()
        } catch {
            alert = message(for: error)
        }
    }

    // MARK: Texts (S-015)

    func reloadTexts() async {
        guard let r = try? await engine?.call("texts.list") else { return }
        texts = (r.array ?? []).compactMap(\.string)
    }

    var canSaveText: Bool { phase == .ready && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// "Metni kaydet": stored under the project name.
    func saveText() async {
        guard canSaveText, let engine else { return }
        let name = project.trimmingCharacters(in: .whitespaces).isEmpty ? ProjectName.standard() : project
        do {
            let r = try await engine.call("texts.save", ["name": .string(name), "text": .string(text)])
            await reloadTexts()
            textNote = L("Saved “\(r["name"]?.string ?? name)”.", "“\(r["name"]?.string ?? name)” kaydedildi.")
        } catch {
            alert = message(for: error)
        }
    }

    func loadText(_ name: String) async {
        guard let engine else { return }
        do {
            let r = try await engine.call("texts.load", ["name": .string(name)])
            text = r["text"]?.string ?? ""
            project = r["name"]?.string ?? name
            textNote = L("Opened “\(project)”.", "“\(project)” açıldı.")
            page = .generate
        } catch {
            alert = message(for: error)
        }
    }

    func removeText(_ name: String) async {
        _ = try? await engine?.call("texts.remove", ["name": .string(name)])
        await reloadTexts()
    }

    /// .txt or .md from "Dosyadan aç" or a drop; the file name becomes the project.
    func openTextFile(_ url: URL) {
        guard ["txt", "md", "markdown"].contains(url.pathExtension.lowercased()) else {
            alert = L("Only .txt and .md files can be opened.", "Yalnızca .txt ve .md dosyaları açılır.")
            return
        }
        guard let s = (try? String(contentsOf: url, encoding: .utf8)) ?? (try? String(contentsOf: url, encoding: .isoLatin1)) else {
            alert = L("Could not read the file: \(url.lastPathComponent)", "Dosya okunamadı: \(url.lastPathComponent)")
            return
        }
        text = s
        project = url.deletingPathExtension().lastPathComponent
        textNote = L("Opened “\(url.lastPathComponent)”.", "“\(url.lastPathComponent)” açıldı.")
        page = .generate
    }

    func chooseTextFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .init(filenameExtension: "md")].compactMap { $0 }
        panel.message = L("Choose the text to read aloud (.txt or .md)", "Seslendirilecek metni seç (.txt ya da .md)")
        if panel.runModal() == .OK, let url = panel.url { openTextFile(url) }
    }

    // MARK: Statistics (S-016)

    /// `text.stats` 0.6 s after typing stops.
    func scheduleStats() {
        statsTask?.cancel()
        textNote = ""
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { textStats = ""; return }
        statsTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            await self?.refreshStats()
        }
    }

    func refreshStats() async {
        guard let engine, phase == .ready else { return }
        let r = try? await engine.call("text.stats", ["text": .string(text), "max_chars": .number(Double(settings.maxChars)),
                                                     "skip_headings": .bool(settings.skipHeadings)])
        guard let r else { return }
        textStats = Format.stats(words: r["words"]?.int ?? 0, chunks: r["chunks"]?.int ?? 0, minutes: r["minutes"]?.double ?? 0)
    }

    // MARK: Settings (S-017)

    func loadSettings() async {
        guard let r = try? await engine?.call("settings.get") else { return }
        settings = GenerationSettings(json: r)
    }

    /// Saves a moment after the last change, so dragging a slider sends one call.
    func settingsChanged() {
        settingsTask?.cancel()
        settingsTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self, let engine = self.engine else { return }
            _ = try? await engine.call("settings.set", self.settings.params)
            await self.refreshStats()
        }
    }

    func resetSettings() {
        settings = GenerationSettings()
        settingsChanged()
    }

    // MARK: Models (S-018)

    /// "İndir" in Settings > Modeller: no confirm window, no generation after.
    func downloadModel(_ m: ModelStatus) {
        guard download?.running != true, !isGenerating else { return }
        download = Download(kind: m.kind, name: m.name, downloaded: m.bytesOnDisk, total: m.approxBytes, thenGenerate: false)
        startDownload()
    }

    // MARK: Import (S-019)

    func chooseImportFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.message = L("Choose the old Missing Sound (Ses Stüdyosu) folder (the one with sesler, metinler, ciktilar inside)", "Eski Missing Sound (Ses Stüdyosu) klasörünü seç (içinde sesler, metinler, ciktilar olan klasör)")
        panel.prompt = L("Import", "İçe aktar")
        if panel.runModal() == .OK, let url = panel.url { Task { await importLibrary(url) } }
    }

    func importLibrary(_ url: URL) async {
        guard let engine else { return }
        importing = true
        defer { importing = false }
        do {
            let r = try await engine.call("library.import", ["path": .string(url.path)])
            importNote = Format.imported(voices: r["voices"]?.int ?? 0, texts: r["texts"]?.int ?? 0, outputs: r["outputs"]?.int ?? 0)
            await reloadVoices()
            await reloadHistory()
            await reloadTexts()
        } catch {
            importNote = message(for: error)
        }
    }

    // MARK: Update (S-020)

    /// Shuts the engine down cleanly before the new version opens.
    func installUpdate() {
        guard !isBusy else { return }
        updater.install { [weak self] in self?.quit() }
    }

    func checkForUpdates() {
        updater.showPopup = true
        Task { await updater.check(userInitiated: true) }
    }
}
