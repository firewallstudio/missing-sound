import SwiftUI
import SesStudyosuKit

/// "Seslendir": project, voice, language, model, text, and the run (S-004, S-005).
struct GenerateView: View {
    @Environment(AppModel.self) private var model
    @State private var droppingText = false

    var body: some View {
        @Bindable var model = model
        let locked = model.isBusy
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Seslendir").font(.system(size: 22, weight: .bold)).padding(.bottom, 2)

            Panel {
                HStack(alignment: .top, spacing: Space.md) {
                    field("Proje adı") { GlassField(placeholder: "Seslendirme", text: $model.project) }
                    field("Ses") { GlassPicker(choices: voiceChoices, selection: $model.voiceSlug) }
                }
                HStack(alignment: .top, spacing: Space.md) {
                    field("Dil") { GlassPicker(choices: model.languages, selection: $model.lang) }
                    field("Model") { GlassPicker(choices: model.modelChoices, selection: $model.modelKey) }
                }
            }
            .disabled(locked)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: Space.sm) {
                    FieldLabel("Metin")
                    textsMenu
                    Button { Task { await model.saveText() } } label: { Label("Kaydet", systemImage: "square.and.arrow.down") }
                        .buttonStyle(SmallGlassButton())
                        .disabled(!model.canSaveText || locked)
                        .help("Metni proje adıyla kaydet (Komut-S)")
                    Spacer()
                    Text(model.textNote.isEmpty ? (model.textStats.isEmpty ? "\(model.wordCount) kelime" : model.textStats) : model.textNote)
                        .font(.system(size: 11)).monospacedDigit()
                        .foregroundStyle(.white.opacity(model.textNote.isEmpty ? 0.5 : 0.8))
                        .lineLimit(1)
                }
                TextEditor(text: $model.text)
                    .font(.system(size: 13.5))
                    .scrollContentBackground(.hidden)
                    .padding(Space.sm)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.06)))
                    .overlay(alignment: .topLeading) {
                        if model.text.isEmpty {
                            Text("Seslendirilecek metni buraya yapıştır. Boş satır paragraf, [beat] uzun duraklama.")
                                .font(.system(size: 13.5))
                                .foregroundStyle(.white.opacity(0.35))
                                .padding(.horizontal, 13)
                                .padding(.vertical, Space.sm)
                                .allowsHitTesting(false)
                        }
                    }
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.10), lineWidth: 1))
                    .overlay {
                        if droppingText {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Brand.red, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                                .overlay(Label("Bırak, metin buraya yüklensin", systemImage: "doc.text").font(.system(size: 13, weight: .semibold)))
                                .allowsHitTesting(false)
                        }
                    }
                    .onDrop(of: [.fileURL], isTargeted: $droppingText) { providers in
                        guard !locked, let p = providers.first else { return false }
                        _ = p.loadObject(ofClass: URL.self) { url, _ in
                            guard let url else { return }
                            Task { @MainActor in AppModel.shared.openTextFile(url) }
                        }
                        return true
                    }
                    .disabled(locked)
            }
            .frame(maxHeight: .infinity)

            runBar
        }
        .padding(.horizontal, 26)
        .padding(.top, 40)
        .padding(.bottom, Space.xl)
    }

    /// Saved texts (S-015): open one, delete one, or open a file.
    private var textsMenu: some View {
        Menu {
            if model.texts.isEmpty {
                Text("Kayıtlı metin yok")
            } else {
                Section("Kayıtlı metinler") {
                    ForEach(model.texts, id: \.self) { name in
                        Button(name) { Task { await model.loadText(name) } }
                    }
                }
                Menu("Sil") {
                    ForEach(model.texts, id: \.self) { name in
                        Button(name, role: .destructive) { Task { await model.removeText(name) } }
                    }
                }
            }
            Divider()
            Button("Dosyadan Aç…") { model.chooseTextFile() }
        } label: {
            Label("Metinler", systemImage: "doc.on.doc")
        }
        .menuStyle(.button)
        .buttonStyle(SmallGlassButton())
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(model.isBusy)
        .help("Kayıtlı metinler ve dosyadan aç (Komut-O)")
    }

    private var voiceChoices: [Choice] {
        [Choice(id: "", name: "Hazır ses")] + model.voices.map { Choice(id: $0.slug, name: $0.name) }
    }

    private func field<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel(title)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Progress, the note from the last run, and the two buttons.
    private var runBar: some View {
        HStack(alignment: .center, spacing: Space.lg) {
            VStack(alignment: .leading, spacing: 6) {
                if let g = model.generation {
                    BrandProgress(value: g.total > 0 ? Double(g.done) / Double(g.total) : 0)
                    HStack(spacing: Space.sm) {
                        Text(g.total > 0 ? Format.parts(done: g.done, total: g.total) : "Hazırlanıyor")
                            .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                        if let r = Format.remaining(g.remaining) {
                            Text("·").foregroundStyle(.white.opacity(0.4))
                            Text(r).font(.system(size: 12)).foregroundStyle(.white.opacity(0.7))
                        }
                    }
                    Text(g.line).font(.system(size: 11)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                } else if !model.lastNote.isEmpty {
                    Text(model.lastNote).font(.system(size: 12)).foregroundStyle(.white.opacity(0.7)).lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(model.generation?.stopping == true ? "Duruyor..." : "Durdur") { model.stop() }
                .buttonStyle(GlassButtonStyle())
                .disabled(!model.isGenerating || model.generation?.stopping == true)
                .opacity(model.isGenerating ? 1 : 0.4)
                .help("Durdur (Komut-Nokta)")
            Button { model.split() } label: { Label("Parçalara böl", systemImage: "square.stack.3d.up") }
                .buttonStyle(GlassButtonStyle())
                .disabled(!model.canGenerate)
                .opacity(model.canGenerate ? 1 : 0.4)
                .help("Üretmeden parçalara böl; duyguları Parçalar'da seçip sonra üretirsin (Komut-Shift-Return)")
            Button {
                model.generate()
            } label: {
                Label("Seslendir", systemImage: "waveform")
            }
            .buttonStyle(BrandButtonStyle())
            .disabled(!model.canGenerate)
            .opacity(model.canGenerate ? 1 : 0.45)
            .help("Seslendir (Komut-Return)")
        }
        .frame(minHeight: 44)
    }
}
