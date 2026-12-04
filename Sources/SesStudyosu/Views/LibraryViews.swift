import AppKit
import SwiftUI
import SesStudyosuKit

/// "Geçmiş": every generation, newest first. Selecting one loads it in the player.
/// (Full history features are M3; M1 needs the list, the selection and playback.)
struct HistoryView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Geçmiş").font(.system(size: 22, weight: .bold)).padding(.horizontal, 26)
            if model.history.isEmpty {
                EmptyState(title: "Henüz üretim yok", symbol: "clock",
                           message: "Seslendir sayfasında ilk sesini üret; burada dinler, Finder'da gösterirsin.")
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(model.history) { row($0) }
                    }
                    .padding(.horizontal, 26)
                    .padding(.bottom, Space.lg)
                }
            }
        }
        .padding(.top, 40)
    }

    private func row(_ e: Entry) -> some View {
        let selected = model.selectedEntry == e.file
        return HStack(spacing: Space.md) {
            Image(systemName: "waveform")
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 34, height: 34)
                .background(Circle().fill(selected ? AnyShapeStyle(Brand.red) : AnyShapeStyle(Color.white.opacity(0.12))))
            VStack(alignment: .leading, spacing: 2) {
                Text(e.project).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                Text([e.voice, e.lang.uppercased(), modelName(e.model), "\(e.words) kelime"].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
            }
            Spacer(minLength: Space.sm)
            VStack(alignment: .trailing, spacing: 2) {
                Text(Format.clock(e.seconds)).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                Text(e.created).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.45))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, Space.sm)
        .modifier(SelectionLook(selected: selected, radius: 12))
        .contentShape(Rectangle())
        .onTapGesture {
            model.selectedEntry = e.file
            if model.player.entry?.file != e.file { model.player.load(e) }
        }
        .onTapGesture(count: 2) {
            model.selectedEntry = e.file
            model.player.load(e)
            model.player.toggle()
        }
        .contextMenu {
            Button("Finder'da Göster") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: e.path)]) }
        }
    }

    private func modelName(_ key: String) -> String {
        ["standart": "Standart", "turbo": "Turbo", "cokdilli": "Çok dilli"][key] ?? key
    }
}

/// "Seslerim": the cloned voices. Adding and removing voices is M2.
struct VoicesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Seslerim").font(.system(size: 22, weight: .bold)).padding(.horizontal, 26)
            if model.voices.isEmpty {
                EmptyState(title: "Henüz ses yok", symbol: "person.wave.2",
                           message: "Klonladığın sesler burada listelenir. Şimdilik modelin hazır sesiyle seslendirebilirsin.")
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(model.voices) { v in
                            HStack(spacing: Space.md) {
                                Image(systemName: "person.wave.2.fill")
                                    .frame(width: 34, height: 34)
                                    .background(Circle().fill(.white.opacity(0.12)))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(v.name).font(.system(size: 13.5, weight: .semibold))
                                    Text("\(v.lang.uppercased()) · \(Format.clock(v.seconds))")
                                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
                                }
                                Spacer()
                                Text(v.created).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.45))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, Space.sm)
                            .modifier(SelectionLook(selected: false, radius: 12))
                        }
                    }
                    .padding(.horizontal, 26)
                }
            }
        }
        .padding(.top, 40)
    }
}
