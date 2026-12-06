import AppKit
import SwiftUI
import SesStudyosuKit

/// "Parçalar": the parts of a text before they become one file (S-024).
/// Listen to each part, fix the text of a bad one and regenerate it, then "Birleştir".
struct PartsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack(alignment: .firstTextBaseline) {
                Text(L("Parts", "Parçalar")).font(.system(size: 22, weight: .bold))
                Spacer()
                if let w = model.work {
                    Text(summary(w)).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.5))
                }
            }
            .padding(.horizontal, 26)
            if model.works.isEmpty {
                EmptyState(title: L("No parts yet", "Henüz parça yok"), symbol: "square.stack.3d.up",
                           message: L("When you press Generate or Split into parts, the text is split into parts that collect here. You choose an emotion for each part, listen, fix the text of a bad one and regenerate it, then merge.", "Seslendir'e ya da Parçalara böl'e basınca metin parçalara bölünür ve burada birikir. Her parçaya duygu seçer, dinler, hatalı olanın metnini düzeltip yeniden üretir, sonra birleştirirsin."))
            } else {
                toolbar.padding(.horizontal, 26)
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(model.parts) { PartRow(part: $0) }
                    }
                    .padding(.horizontal, 26)
                    .padding(.bottom, Space.lg)
                }
            }
        }
        .padding(.top, 40)
        .alert(L("Delete the parts of “\(model.workToRemove?.title ?? "")”?", "“\(model.workToRemove?.title ?? "")” parçaları silinsin mi?"),
               isPresented: Binding(get: { model.workToRemove != nil }, set: { if !$0 { model.workToRemove = nil } })) {
            Button(L("Delete", "Sil"), role: .destructive) {
                if let w = model.workToRemove { Task { await model.removeWork(w) } }
            }
            Button(L("Cancel", "Vazgeç"), role: .cancel) { model.workToRemove = nil }
        } message: {
            Text(L("The generated parts of this text are deleted. Merged audio in History stays. This cannot be undone.", "Bu metnin üretilmiş parçaları silinir. Geçmiş'teki birleştirilmiş sesler kalır. Bu geri alınamaz."))
        }
    }

    private func summary(_ w: Work) -> String {
        var s = [L("\(Format.parts(done: w.ready, total: w.total)) ready", "\(w.ready) / \(w.total) parça hazır")]
        if w.failed > 0 { s.append(L("\(w.failed) failed", "\(w.failed) hatalı")) }
        if w.seconds > 0 { s.append(Format.clock(w.seconds)) }
        return s.joined(separator: " · ")
    }

    /// Which text, its progress or state, and the actions.
    private var toolbar: some View {
        Panel(padding: Space.md) {
            HStack(spacing: Space.sm) {
                GlassPicker(choices: model.works.map { Choice(id: $0.id, name: "\($0.title) · \($0.created)") },
                            selection: Binding(get: { model.workID ?? "" }, set: { id in Task { await model.openWork(id) } }))
                    .frame(maxWidth: 320)
                    .disabled(model.isGenerating)
                    .help(L("Which text's parts", "Hangi metnin parçaları"))
                Button { model.workToRemove = model.work } label: { Image(systemName: "trash") }
                    .buttonStyle(GlassButtonStyle())
                    .disabled(model.isGenerating || model.work == nil)
                    .help(L("Delete this text's parts", "Bu metnin parçalarını sil"))
                Spacer(minLength: Space.sm)
                if model.isGenerating {
                    Button(model.generation?.stopping == true ? L("Stopping...", "Duruyor...") : L("Stop", "Durdur")) { model.stop() }
                        .buttonStyle(GlassButtonStyle())
                        .disabled(model.generation?.stopping == true)
                        .help(L("Stop (Command-Period)", "Durdur (Komut-Nokta)"))
                } else if !model.missingParts.isEmpty || model.parts.contains(where: model.isEdited) {
                    Button { model.generateMissing() } label: {
                        Label(model.work?.ready == 0 ? L("Generate", "Üret") : L("Generate missing", "Eksikleri üret"), systemImage: model.work?.ready == 0 ? "waveform" : "arrow.clockwise")
                    }
                        .buttonStyle(GlassButtonStyle())
                        .disabled(model.phase != .ready || model.isBusy)
                        .help(L("Generate the parts with no audio or with changed text (Command-R)", "Sesi olmayan ve metni değişen parçaları üret (Komut-R)"))
                }
                Button { model.merge() } label: { Label(model.merging ? L("Merging…", "Birleştiriliyor…") : L("Merge", "Birleştir"), systemImage: "arrow.triangle.merge") }
                    .buttonStyle(BrandButtonStyle())
                    .disabled(!model.canMerge)
                    .opacity(model.canMerge ? 1 : 0.45)
                    .help(model.canMerge ? L("Make one audio file from the parts and add it to History (Command-B)", "Parçaları tek ses dosyası yap ve Geçmiş'e ekle (Komut-B)") : L("Every part must be ready first", "Önce bütün parçalar hazır olmalı"))
            }
            if let g = model.generation {
                BrandProgress(value: g.total > 0 ? Double(g.done) / Double(g.total) : 0)
                HStack(spacing: Space.sm) {
                    Text(g.total > 0 ? Format.parts(done: g.done, total: g.total) : L("Preparing", "Hazırlanıyor"))
                        .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                    if let r = Format.remaining(g.remaining) {
                        Text("·").foregroundStyle(.white.opacity(0.4))
                        Text(r).font(.system(size: 12)).foregroundStyle(.white.opacity(0.7))
                    }
                    Text(g.line).font(.system(size: 11)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                }
            } else if let w = model.work, !w.merged.isEmpty {
                note(L("Merged. If you change a part, you can merge again.", "Birleştirildi. Bir parçayı değiştirirsen yeniden birleştirebilirsin."), symbol: "checkmark.circle.fill")
            } else if !model.lastNote.isEmpty {
                note(model.lastNote, symbol: "info.circle")
            }
        }
    }

    private func note(_ text: String, symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.65)).lineLimit(2)
    }
}

/// One part: number and state, its editable text, length, play and regenerate.
private struct PartRow: View {
    @Environment(AppModel.self) private var model
    let part: Part

    var body: some View {
        let edited = model.isEdited(part)
        let busy = model.isGenerating(part)
        HStack(alignment: .top, spacing: Space.md) {
            badge(busy: busy, edited: edited)
            VStack(alignment: .leading, spacing: 4) {
                TextField(L("The part's text", "Parçanın metni"), text: Binding(get: { model.draft(for: part) }, set: { model.drafts[part.index] = $0 }),
                          axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .lineLimit(1...8)
                    .disabled(model.isGenerating)
                    .onSubmit { Task { await model.saveDraft(part) } }
                if edited {
                    caption(L("The text changed. Regenerate to read it with this text.", "Metin değişti. Yeniden üretince bu metinle okunur."), color: .orange)
                } else if part.status == .failed {
                    caption(part.error, color: Color(red: 1, green: 0.5, blue: 0.47))
                } else if part.status == .waiting {
                    caption(busy ? L("Generating…", "Üretiliyor…") : L("No audio yet, waiting to be generated.", "Sesi yok, üretilmeyi bekliyor."), color: .white.opacity(0.5))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !model.workStyles.isEmpty { styleMenu }
            Text(part.status == .ready ? Format.clock(part.seconds) : "–")
                .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                .foregroundStyle(.white.opacity(part.status == .ready ? 0.9 : 0.35))
                .frame(minWidth: 34, alignment: .trailing)
                .padding(.top, 6)
            Button { model.play(part) } label: {
                Image(systemName: model.isPlaying(part) ? "pause.fill" : "play.fill").frame(width: 14)
            }
            .buttonStyle(GlassButtonStyle())
            .disabled(part.status != .ready)
            .opacity(part.status == .ready ? 1 : 0.4)
            .help(L("Listen to this part", "Bu parçayı dinle"))
            Button { model.regenerate(part) } label: {
                Image(systemName: "arrow.clockwise").frame(width: 14)
            }
            .buttonStyle(GlassButtonStyle())
            .disabled(model.phase != .ready || model.isBusy)
            .opacity(model.isBusy ? 0.4 : 1)
            .help(edited ? L("Regenerate with the new text", "Yeni metinle yeniden üret") : L("Regenerate this part", "Bu parçayı yeniden üret"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, Space.sm)
        .modifier(SelectionLook(selected: model.isPlaying(part), radius: 12))
    }

    /// Which recording of the voice reads this part: the main one or one of its emotions (S-028).
    private var styleMenu: some View {
        let chosen = model.workStyles.contains { $0.key == part.style }
        return Menu {
            Button { model.setStyle(part, "") } label: {
                if chosen { Text(L("Main voice", "Ana ses")) } else { Label(L("Main voice", "Ana ses"), systemImage: "checkmark") }
            }
            Divider()
            ForEach(model.workStyles) { s in
                Button { model.setStyle(part, s.key) } label: {
                    if s.key == part.style { Label(s.name, systemImage: "checkmark") } else { Text(s.name) }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(model.styleName(part)).font(.system(size: 11.5, weight: chosen ? .semibold : .regular)).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 7.5, weight: .bold)).opacity(0.6)
            }
            .foregroundStyle(.white.opacity(chosen ? 1 : 0.6))
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(Capsule().fill(chosen ? Brand.red.opacity(0.7) : Color.white.opacity(0.08)))
            .overlay(Capsule().strokeBorder(.white.opacity(0.10), lineWidth: 1))
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .padding(.top, 3)
        .disabled(model.isGenerating)
        .help(L("Which emotion reads this part", "Bu parça hangi duyguyla okunsun"))
    }

    private func caption(_ text: String, color: Color) -> some View {
        Text(text).font(.system(size: 11)).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
    }

    /// The part's number in a circle: red failed, orange edited, green ready, grey waiting.
    private func badge(busy: Bool, edited: Bool) -> some View {
        let color: Color = part.status == .failed ? Brand.red
            : edited ? .orange
            : part.status == .ready ? Color.green.opacity(0.75) : Color.white.opacity(0.14)
        return ZStack {
            Circle().fill(color)
            if busy {
                ProgressView().controlSize(.small)
            } else {
                Text("\(part.index + 1)").font(.system(size: 11.5, weight: .bold)).monospacedDigit()
                    .minimumScaleFactor(0.6).lineLimit(1).padding(.horizontal, 3)
            }
        }
        .frame(width: 30, height: 30)
        .help(part.status == .failed ? L("Could not be generated", "Üretilemedi") : edited ? L("Text changed", "Metni değişti") : part.status == .ready ? L("Ready", "Hazır") : L("Waiting", "Bekliyor"))
    }
}
