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
                Text(L("My Voices", "Seslerim")).font(.system(size: 22, weight: .bold))
                Spacer()
                Button { model.openVoiceForm() } label: { Label(L("Clone a voice", "Ses klonla"), systemImage: "plus") }
                    .buttonStyle(BrandButtonStyle())
                    .disabled(model.phase != .ready)
                    .help(L("Clone a new voice (Command-N)", "Yeni ses klonla (Komut-N)"))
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
                    .overlay(Label(L("Drop to clone a voice from this recording", "Bırak, bu kayıttan ses klonlansın"), systemImage: "waveform.badge.plus")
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
        .alert(L("Delete “\(model.voiceToRemove?.name ?? "")”?", "“\(model.voiceToRemove?.name ?? "")” silinsin mi?"),
               isPresented: Binding(get: { model.voiceToRemove != nil }, set: { if !$0 { model.voiceToRemove = nil } })) {
            Button(L("Delete", "Sil"), role: .destructive) {
                if let v = model.voiceToRemove { Task { await model.removeVoice(v) } }
            }
            Button(L("Cancel", "Vazgeç"), role: .cancel) { model.voiceToRemove = nil }
        } message: {
            Text(L("The reference recording and emotion recordings are deleted. Generations made with this voice stay in History.", "Referans kaydı ve duygu kayıtları silinir. Bu sesle yapılmış üretimler Geçmiş'te kalır."))
        }
        .alert(L("Delete the emotion “\(model.styleToRemove?.style.name ?? "")”?", "“\(model.styleToRemove?.style.name ?? "")” duygusu silinsin mi?"),
               isPresented: Binding(get: { model.styleToRemove != nil }, set: { if !$0 { model.styleToRemove = nil } })) {
            Button(L("Delete", "Sil"), role: .destructive) {
                if let r = model.styleToRemove { Task { await model.removeStyle(r) } }
            }
            Button(L("Cancel", "Vazgeç"), role: .cancel) { model.styleToRemove = nil }
        } message: {
            Text(L("This emotion recording of the voice “\(model.styleToRemove?.voice.name ?? "")” is deleted. Parts you chose this emotion for are read with the main recording.", "“\(model.styleToRemove?.voice.name ?? "")” sesinin bu duygu kaydı silinir. Bu duyguyu seçtiğin parçalar ana kayıtla okunur."))
        }
    }

    private var builtIn: some View {
        let selected = model.voiceSlug.isEmpty
        return HStack(spacing: Space.md) {
            avatar("sparkles", selected: selected)
            VStack(alignment: .leading, spacing: 2) {
                Text(L("Built-in voice", "Hazır ses")).font(.system(size: 13.5, weight: .semibold))
                Text(L("The model's own voice · no clone needed", "Modelin kendi sesi · klon gerekmez")).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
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
        return VStack(alignment: .leading, spacing: Space.sm) {
          HStack(spacing: Space.md) {
            avatar("person.wave.2.fill", selected: selected)
            VStack(alignment: .leading, spacing: 2) {
                Text(v.name).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                Text([languageName(v.lang), L("\(Int(v.seconds.rounded())) s recording", "\(Int(v.seconds.rounded())) sn kayıt"), v.note].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
            }
            Spacer(minLength: Space.sm)
            Text(shortDate(v.created)).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.45))
            Button { model.previewVoice(v) } label: {
                Image(systemName: playing ? "stop.fill" : "play.fill").font(.system(size: 11, weight: .bold))
            }
            .buttonStyle(GlassButtonStyle())
            .help(playing ? L("Stop", "Durdur") : L("Listen to the reference recording", "Referans kaydını dinle"))
            Button { model.voiceToRemove = v } label: {
                Image(systemName: "trash").font(.system(size: 11, weight: .bold))
            }
            .buttonStyle(GlassButtonStyle())
            .help(L("Delete the voice", "Sesi sil"))
          }
          styles(v)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, Space.sm)
        .modifier(SelectionLook(selected: selected, radius: 12))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { model.voiceSlug = v.slug; model.previewVoice(v) }
        .onTapGesture { model.voiceSlug = v.slug }
        .contextMenu {
            Button(L("Listen", "Dinle")) { model.previewVoice(v) }
            Button(L("Add Emotion…", "Duygu Ekle…")) { model.openStyleForm(for: v) }
            Button(L("Show in Finder", "Finder'da Göster")) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: v.path)]) }
            Divider()
            Button(L("Delete…", "Sil…"), role: .destructive) { model.voiceToRemove = v }
        }
    }

    /// The voice's emotions (S-028): "Ana ses" is the main recording, each chip is another recording
    /// of the same person in that mood. A part with no emotion chosen uses the main recording.
    private func styles(_ v: Voice) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Text(v.styles.isEmpty ? L("No emotion recordings", "Duygu kaydı yok") : L("Emotions", "Duygular")).font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
                ForEach(v.styles) { s in
                    let playing = model.playingVoice == model.styleKey(v, s)
                    HStack(spacing: 2) {
                        Button { model.previewStyle(v, s) } label: {
                            HStack(spacing: 5) {
                                Image(systemName: playing ? "stop.fill" : "play.fill").font(.system(size: 8, weight: .bold))
                                Text(s.name).font(.system(size: 11.5, weight: .medium)).lineLimit(1)
                            }
                            .padding(.leading, 9).padding(.trailing, 4).frame(height: 24).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(playing ? L("Stop", "Durdur") : L("Listen to the \(s.name) recording · \(Int(s.seconds.rounded())) s", "\(s.name) kaydını dinle · \(Int(s.seconds.rounded())) sn"))
                        Button { model.styleToRemove = StyleRef(voice: v, style: s) } label: {
                            Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.white.opacity(0.55))
                                .frame(width: 20, height: 24).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(L("Delete the emotion \(s.name)", "\(s.name) duygusunu sil"))
                    }
                    .background(Capsule().fill(.white.opacity(playing ? 0.22 : 0.10)))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.10), lineWidth: 1))
                }
                Button { model.openStyleForm(for: v) } label: { Label(L("Add emotion", "Duygu ekle"), systemImage: "plus") }
                    .buttonStyle(SmallGlassButton())
                    .disabled(model.phase != .ready)
                    .help(L("Add a recording of this voice read with an emotion, such as happy or sad", "Bu sese mutlu, üzgün gibi bir duyguyla okunmuş kayıt ekle"))
            }
        }
        .padding(.leading, 34 + Space.md)
    }

    private var empty: some View {
        VStack(spacing: Space.sm) {
            Image(systemName: "person.wave.2").font(.system(size: 28, weight: .light)).foregroundStyle(.white.opacity(0.45))
            Text(L("No cloned voices yet", "Henüz klonlanmış ses yok")).font(.system(size: 15, weight: .semibold))
            Text(L("Choose a clean 15–20 second recording of yourself, drag it here, or record with the microphone.", "15–20 saniyelik temiz bir kaydını seç, buraya sürükle ya da mikrofonla kaydet."))
                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.55)).multilineTextAlignment(.center)
            Button { model.openVoiceForm() } label: { Label(L("Clone a voice", "Ses klonla"), systemImage: "plus") }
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
