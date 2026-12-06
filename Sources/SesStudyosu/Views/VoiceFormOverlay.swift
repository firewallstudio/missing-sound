import AppKit
import SwiftUI
import UniformTypeIdentifiers
import SesStudyosuKit

/// "Ses klonla": from a file (S-008) or the microphone (S-009). Drawn inside the
/// window like DownloadOverlay. Engine errors show here and the window stays open.
struct VoiceFormOverlay: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.voiceForm != nil {
            ZStack {
                Color.black.opacity(0.45).ignoresSafeArea().onTapGesture {}
                card
                    .padding(Space.xxl)
                    .frame(width: 500)
                    .darkGlass(radius: 22)
                    .shadow(color: .black.opacity(0.4), radius: 20, y: 8)
            }
        }
    }

    private var card: some View {
        @Bindable var model = model
        let form = model.voiceForm ?? VoiceForm()
        let binding = Binding<VoiceForm>(get: { model.voiceForm ?? VoiceForm() }, set: { model.voiceForm = $0 })
        return VStack(alignment: .leading, spacing: Space.lg) {
            HStack {
                Text(form.styleOf.map { L("Add emotion · \($0.name)", "Duygu ekle · \($0.name)") } ?? L("Clone a voice", "Ses klonla")).font(.system(size: 17, weight: .bold)).lineLimit(1)
                Spacer()
                sourcePicker(form.source)
            }

            VStack(alignment: .leading, spacing: 6) {
                FieldLabel(form.styleOf == nil ? L("Name", "Ad") : L("Emotion", "Duygu"))
                GlassField(placeholder: form.styleOf == nil ? L("For example: My voice", "Örneğin: Benim sesim") : L("For example: Happy", "Örneğin: Mutlu"), text: binding.name)
                if form.styleOf != nil {
                    // Ready names; any other name can be typed
                    HStack(spacing: 6) {
                        ForEach(model.styleSuggestions, id: \.self) { s in
                            Button(s) { model.voiceForm?.name = s }
                                .buttonStyle(SmallGlassButton())
                                .opacity(form.name == s ? 1 : 0.7)
                        }
                    }
                }
            }

            if form.source == .file {
                fileRow(form)
            } else {
                RecordPanel()
            }

            if form.styleOf == nil {
                HStack(alignment: .top, spacing: Space.md) {
                    VStack(alignment: .leading, spacing: 6) {
                        FieldLabel(L("Language", "Dil"))
                        GlassPicker(choices: model.languages, selection: binding.lang)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        FieldLabel(L("Note", "Not"))
                        GlassField(placeholder: L("Optional", "İsteğe bağlı"), text: binding.note)
                    }
                }
            }

            Label(form.styleOf == nil
                  ? L("Tip: 15–20 seconds, in a quiet room, one person speaking; no music or echo. A recording under 6 seconds is not accepted; one over 40 seconds is cut.", "İpucu: 15–20 saniye, sessiz bir odada, tek kişi konuşsun; müzik ve yankı olmasın. 6 saniyeden kısa kayıt kabul edilmez, 40 saniyeden uzunu kesilir.")
                  : L("Tip: have the same person read for 15–20 seconds with this emotion. When you choose this emotion for a part on Parts, that part is cloned from this recording; the others are read with the main recording.", "İpucu: aynı kişi bu duyguyla 15–20 saniye okusun. Parçalar'da bir parçaya bu duyguyu seçince o parça bu kayıttan klonlanır; seçmediklerin ana kayıtla okunur."),
                  systemImage: "lightbulb")
                .font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.6))
                .fixedSize(horizontal: false, vertical: true)

            if let e = form.error {
                Label(e, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(red: 1, green: 0.55, blue: 0.5))
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: Space.sm) {
                if form.saving { ProgressView().controlSize(.small); Text(L("Processing the recording…", "Kayıt işleniyor…")).font(.system(size: 12)) }
                Spacer()
                Button(L("Cancel", "Vazgeç")) { model.closeVoiceForm() }
                    .buttonStyle(GlassButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button(L("Save", "Kaydet")) { Task { await model.saveVoice() } }
                    .buttonStyle(BrandButtonStyle())
                    .disabled(!form.canSave)
                    .opacity(form.canSave ? 1 : 0.45)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .noInitialFocus()
    }

    private func sourcePicker(_ source: VoiceForm.Source) -> some View {
        HStack(spacing: 2) {
            ForEach([(VoiceForm.Source.file, L("From file", "Dosyadan"), "doc"), (.microphone, L("From microphone", "Mikrofonla"), "mic")], id: \.1) { s, title, icon in
                Button {
                    model.recorder.reset()
                    model.voiceForm?.source = s
                    model.voiceForm?.path = ""
                    model.voiceForm?.error = nil
                } label: {
                    Label(title, systemImage: icon)
                        .font(.system(size: 12, weight: source == s ? .semibold : .regular))
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .background(Capsule().fill(source == s ? Brand.red.opacity(0.85) : .clear))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Capsule().fill(.white.opacity(0.08)))
    }

    private func fileRow(_ form: VoiceForm) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel(L("Recording file", "Kayıt dosyası"))
            HStack(spacing: Space.sm) {
                Image(systemName: form.path.isEmpty ? "waveform" : "checkmark.circle.fill")
                    .foregroundStyle(form.path.isEmpty ? Color.white.opacity(0.4) : Color.green)
                Text(form.path.isEmpty ? L("Choose a wav, mp3, m4a or flac, or drag it here", "wav, mp3, m4a ya da flac seç veya buraya sürükle") : (form.path as NSString).lastPathComponent)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.white.opacity(form.path.isEmpty ? 0.5 : 1))
                    .lineLimit(1).truncationMode(.middle)
                Spacer()
                Button(L("Choose file…", "Dosya seç…")) { choose() }.buttonStyle(GlassButtonStyle())
            }
            .padding(.leading, 10)
            .padding(.trailing, 4)
            .frame(height: 38)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.10), lineWidth: 1))
            .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                _ = providers.first?.loadObject(ofClass: URL.self) { url, _ in
                    guard let url, VoiceRules.accepts(url) else { return }
                    Task { @MainActor in VoiceFormOverlay.setFile(url, on: AppModel.shared) }
                }
                return true
            }
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = VoiceRules.extensions.compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = false
        panel.message = model.voiceForm?.styleOf == nil ? L("Choose the recording to clone the voice from", "Sesini klonlamak istediğin kaydı seç") : L("Choose the recording read with this emotion", "Bu duyguyla okunmuş kaydı seç")
        if panel.runModal() == .OK, let url = panel.url { Self.setFile(url, on: model) }
    }

    static func setFile(_ url: URL, on model: AppModel) {
        model.voiceForm?.path = url.path
        model.voiceForm?.error = nil
        if model.voiceForm?.name.isEmpty == true, model.voiceForm?.styleOf == nil { model.voiceForm?.name = VoiceRules.suggestedName(for: url) }
    }
}

/// Microphone recording: timer, level meter, start/stop. "Kaydet" needs 6 seconds (S-009).
struct RecordPanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let r = model.recorder
        VStack(alignment: .leading, spacing: Space.sm) {
            FieldLabel(L("Microphone recording", "Mikrofon kaydı"))
            HStack(spacing: Space.md) {
                Button {
                    if r.state == .recording { r.stop() } else { model.voiceForm?.path = ""; r.start() }
                } label: {
                    Image(systemName: r.state == .recording ? "stop.fill" : "mic.fill")
                        .font(.system(size: 15, weight: .bold))
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Brand.red))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(r.state == .recording ? L("Finish recording", "Kaydı bitir") : L("Start recording", "Kayda başla"))

                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(Format.clock(r.seconds)).font(.system(size: 15, weight: .semibold)).monospacedDigit()
                        Spacer()
                        Text(status(r)).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                    }
                    LevelMeter(level: r.level)
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.06)))
            if r.state == .denied {
                HStack {
                    Text(L("No microphone permission. Allow Missing Sound in System Settings > Privacy & Security > Microphone.", "Mikrofon izni yok. Sistem Ayarları > Gizlilik ve Güvenlik > Mikrofon'dan Missing Sound'a izin ver."))
                        .font(.system(size: 11.5)).foregroundStyle(Color(red: 1, green: 0.55, blue: 0.5))
                        .fixedSize(horizontal: false, vertical: true)
                    Button(L("Open Settings", "Ayarları aç")) { Recorder.openPrivacySettings() }.buttonStyle(GlassButtonStyle())
                }
            }
        }
    }

    private func status(_ r: Recorder) -> String {
        switch r.state {
        case .idle: L("Press the microphone to start", "Başlamak için mikrofona bas")
        case .asking: L("Waiting for microphone permission…", "Mikrofon izni bekleniyor…")
        case .denied: L("No permission", "İzin yok")
        case .recording:
            VoiceRules.canSaveRecording(seconds: r.seconds) ? L("Recording · stop to finish", "Kaydediliyor · bitirmek için dur") :
                L("At least \(Int(VoiceRules.minSeconds - r.seconds.rounded(.down))) s more", "En az \(Int(VoiceRules.minSeconds - r.seconds.rounded(.down))) sn daha")
        case .finished:
            r.canSave ? L("Recording ready", "Kayıt hazır") : L("Recording too short, at least 6 s", "Kayıt çok kısa, en az 6 sn")
        }
    }
}

/// A row of bars that follows the microphone level.
struct LevelMeter: View {
    let level: Double

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<24, id: \.self) { i in
                let on = Double(i) / 24 < level
                Capsule()
                    .fill(on ? (i > 19 ? Color.yellow : Brand.red) : Color.white.opacity(0.12))
                    .frame(height: 8)
            }
        }
        .animation(.linear(duration: 0.05), value: level)
    }
}
