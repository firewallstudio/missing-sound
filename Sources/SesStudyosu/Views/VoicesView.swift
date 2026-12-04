import AppKit
import SwiftUI
import UniformTypeIdentifiers
import SesStudyosuKit

/// "Seslerim": the model's built-in voice and every cloned voice (S-007, S-010).
/// The selected row is the voice Seslendir uses. Drop an audio file here to clone it (S-008).
struct VoicesView: View {
    @Environment(AppModel.self) private var model
    @State private var dropping = false

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: Space.md) {
            HStack(alignment: .firstTextBaseline) {
                Text("Seslerim").font(.system(size: 22, weight: .bold))
                Spacer()
                Button { model.openVoiceForm() } label: { Label("Ses klonla", systemImage: "plus") }
                    .buttonStyle(BrandButtonStyle())
                    .disabled(model.phase != .ready)
                    .help("Yeni ses klonla (Komut-N)")
            }
            .padding(.horizontal, 26)

            ScrollView {
                LazyVStack(spacing: 6) {
                    builtIn
                    ForEach(model.voices) { row($0) }
                    if model.voices.isEmpty { empty }
                }
                .padding(.horizontal, 26)
                .padding(.bottom, Space.lg)
            }
        }
        .padding(.top, 40)
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Brand.red, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Brand.red.opacity(0.08)))
                    .overlay(Label("Bırak, bu kayıttan ses klonlansın", systemImage: "waveform.badge.plus")
                        .font(.system(size: 14, weight: .semibold)))
                    .padding(Space.lg)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $dropping) { providers in
            guard let p = providers.first else { return false }
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                guard let url, VoiceRules.accepts(url) else { return }
                Task { @MainActor in AppModel.shared.openVoiceForm(file: url) }
            }
            return true
        }
        .alert("“\(model.voiceToRemove?.name ?? "")” silinsin mi?",
               isPresented: Binding(get: { model.voiceToRemove != nil }, set: { if !$0 { model.voiceToRemove = nil } })) {
            Button("Sil", role: .destructive) {
                if let v = model.voiceToRemove { Task { await model.removeVoice(v) } }
            }
            Button("Vazgeç", role: .cancel) { model.voiceToRemove = nil }
        } message: {
            Text("Referans kaydı silinir. Bu sesle yapılmış üretimler Geçmiş'te kalır.")
        }
    }

    private var builtIn: some View {
        let selected = model.voiceSlug.isEmpty
        return HStack(spacing: Space.md) {
            avatar("sparkles", selected: selected)
            VStack(alignment: .leading, spacing: 2) {
                Text("Hazır ses").font(.system(size: 13.5, weight: .semibold))
                Text("Modelin kendi sesi · klon gerekmez").font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, Space.sm)
        .modifier(SelectionLook(selected: selected, radius: 12))
        .contentShape(Rectangle())
        .onTapGesture { model.voiceSlug = "" }
    }

    private func row(_ v: Voice) -> some View {
        let selected = model.voiceSlug == v.slug
        let playing = model.playingVoice == v.slug
        return HStack(spacing: Space.md) {
            avatar("person.wave.2.fill", selected: selected)
            VStack(alignment: .leading, spacing: 2) {
                Text(v.name).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                Text([languageName(v.lang), "\(Int(v.seconds.rounded())) sn kayıt", v.note].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
            }
            Spacer(minLength: Space.sm)
            Text(shortDate(v.created)).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.45))
            Button { model.previewVoice(v) } label: {
                Image(systemName: playing ? "stop.fill" : "play.fill").font(.system(size: 11, weight: .bold))
            }
            .buttonStyle(GlassButtonStyle())
            .help(playing ? "Durdur" : "Referans kaydını dinle")
            Button { model.voiceToRemove = v } label: {
                Image(systemName: "trash").font(.system(size: 11, weight: .bold))
            }
            .buttonStyle(GlassButtonStyle())
            .help("Sesi sil")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, Space.sm)
        .modifier(SelectionLook(selected: selected, radius: 12))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { model.voiceSlug = v.slug; model.previewVoice(v) }
        .onTapGesture { model.voiceSlug = v.slug }
        .contextMenu {
            Button("Dinle") { model.previewVoice(v) }
            Button("Finder'da Göster") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: v.path)]) }
            Divider()
            Button("Sil…", role: .destructive) { model.voiceToRemove = v }
        }
    }

    private var empty: some View {
        VStack(spacing: Space.sm) {
            Image(systemName: "person.wave.2").font(.system(size: 28, weight: .light)).foregroundStyle(.white.opacity(0.45))
            Text("Henüz klonlanmış ses yok").font(.system(size: 15, weight: .semibold))
            Text("15–20 saniyelik temiz bir kaydını seç, buraya sürükle ya da mikrofonla kaydet.")
                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.55)).multilineTextAlignment(.center)
            Button { model.openVoiceForm() } label: { Label("Ses klonla", systemImage: "plus") }
                .buttonStyle(BrandButtonStyle())
                .padding(.top, Space.xs)
        }
        .frame(maxWidth: 360)
        .padding(.top, 70)
    }

    private func avatar(_ symbol: String, selected: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .semibold))
            .frame(width: 34, height: 34)
            .background(Circle().fill(selected ? AnyShapeStyle(Brand.red) : AnyShapeStyle(Color.white.opacity(0.12))))
    }

    private func languageName(_ code: String) -> String {
        model.languages.first { $0.id == code }?.name ?? code.uppercased()
    }

    private func shortDate(_ s: String) -> String { String(s.prefix(10)) }
}
