import AppKit
import SwiftUI
import SesStudyosuKit

/// "Geçmiş": every generation, newest first (S-011). The selected row shows its
/// details and actions: open the text (S-013), show in Finder or drag out (S-012), delete (S-014).
struct HistoryView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: Space.md) {
            HStack(alignment: .firstTextBaseline) {
                Text("Geçmiş").font(.system(size: 22, weight: .bold))
                Spacer()
                if !model.history.isEmpty {
                    Text("\(model.history.count) üretim · \(Format.clock(model.history.reduce(0) { $0 + $1.seconds }))")
                        .font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.5))
                }
            }
            .padding(.horizontal, 26)
            if model.history.isEmpty {
                EmptyState(title: "Henüz üretim yok", symbol: "clock",
                           message: "Seslendir sayfasında ilk sesini üret; burada dinler, Finder'da gösterir ya da başka uygulamaya sürüklersin.")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(Days.group(model.history, created: \.created)) { day in
                            dayHeader(day)
                            if !model.collapsedDays.contains(day.key) {
                                ForEach(day.items) { row($0) }
                            }
                        }
                    }
                    .padding(.horizontal, 26)
                    .padding(.bottom, Space.lg)
                }
            }
        }
        .padding(.top, 40)
        .onDeleteCommand { if let e = model.selected { model.entryToRemove = e } }
        .alert("“\(model.entryToRemove?.title ?? "")” silinsin mi?",
               isPresented: Binding(get: { model.entryToRemove != nil }, set: { if !$0 { model.entryToRemove = nil } })) {
            Button("Sil", role: .destructive) {
                if let e = model.entryToRemove { Task { await model.removeEntry(e) } }
            }
            Button("Vazgeç", role: .cancel) { model.entryToRemove = nil }
        } message: {
            Text("Ses dosyası ve metni silinir. Bu geri alınamaz.")
        }
    }

    /// "Bugün · 3 üretim · 12:40": click folds the day shut or open (S-025).
    private func dayHeader(_ day: DayGroup<Entry>) -> some View {
        let closed = model.collapsedDays.contains(day.key)
        return Button {
            if closed { model.collapsedDays.remove(day.key) } else { model.collapsedDays.insert(day.key) }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .rotationEffect(.degrees(closed ? 0 : 90))
                    .frame(width: 12)
                Text(Days.title(day.key)).font(.system(size: 12, weight: .semibold))
                Text("\(day.items.count) üretim · \(Format.clock(day.items.reduce(0) { $0 + $1.seconds }))")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
                Spacer()
            }
            .foregroundStyle(.white.opacity(0.75))
            .padding(.horizontal, 4)
            .padding(.top, Space.sm)
            .padding(.bottom, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(closed ? "Bu günü aç" : "Bu günü kapat")
    }

    private func row(_ e: Entry) -> some View {
        let selected = model.selectedEntry == e.file
        return VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.md) {
                Image(systemName: model.player.entry?.file == e.file && model.player.isPlaying ? "speaker.wave.2.fill" : "waveform")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(selected ? AnyShapeStyle(Brand.red) : AnyShapeStyle(Color.white.opacity(0.12))))
                VStack(alignment: .leading, spacing: 2) {
                    Text(e.title).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                    Text([e.voice.isEmpty ? "Hazır ses" : e.voice, e.created].joined(separator: " · "))
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                }
                Spacer(minLength: Space.sm)
                Text(Format.clock(e.seconds)).font(.system(size: 12.5, weight: .semibold)).monospacedDigit()
            }
            if selected { details(e) }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, Space.sm)
        .modifier(SelectionLook(selected: selected, radius: 12))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            model.select(e)
            model.player.toggle()
        }
        .onTapGesture { model.select(e) }
        .onDrag {
            // Finder, DaVinci Resolve and others get the WAV itself.
            NSItemProvider(contentsOf: URL(fileURLWithPath: e.path)) ?? NSItemProvider()
        }
        .contextMenu {
            Button("Oynat") { model.select(e); model.player.toggle() }
            Button("Metnini Aç") { Task { await model.openText(of: e) } }.disabled(e.textPath.isEmpty)
            Button("Finder'da Göster") { model.reveal(e) }
            Divider()
            Button("Sil…", role: .destructive) { model.entryToRemove = e }
        }
    }

    /// Language, model, words, and the actions of the selected entry.
    private func details(_ e: Entry) -> some View {
        HStack(spacing: Space.sm) {
            Text([languageName(e.lang), modelName(e.model), "\(e.words) kelime"].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
                .padding(.leading, 34 + Space.md)
            Spacer()
            Button { Task { await model.openText(of: e) } } label: { Label("Metnini aç", systemImage: "doc.text") }
                .buttonStyle(GlassButtonStyle())
                .disabled(e.textPath.isEmpty)
                .opacity(e.textPath.isEmpty ? 0.45 : 1)
                .help(e.textPath.isEmpty ? "Bu eski kaydın metni saklanmamış" : "Metni ve proje adını Seslendir sayfasına koy")
            Button { model.reveal(e) } label: { Label("Finder'da göster", systemImage: "folder") }
                .buttonStyle(GlassButtonStyle())
            Button { model.entryToRemove = e } label: { Image(systemName: "trash") }
                .buttonStyle(GlassButtonStyle())
                .help("Üretimi sil")
        }
        .font(.system(size: 11.5))
    }

    private func languageName(_ code: String) -> String {
        model.languages.first { $0.id == code }?.name ?? code.uppercased()
    }

    private func modelName(_ key: String) -> String {
        ["standart": "Standart", "turbo": "Turbo", "cokdilli": "Çok dilli"][key] ?? key
    }
}
