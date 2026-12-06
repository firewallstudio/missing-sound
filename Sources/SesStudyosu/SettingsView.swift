import AppKit
import SwiftUI
import SesStudyosuKit

/// The Settings window (Command-Comma), Missing's layout: pages on the left, red pill.
struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("Settings", "Ayarlar")).font(.system(size: 15, weight: .bold))
                    .padding(.horizontal, 10).padding(.top, 40).padding(.bottom, 14)
                ForEach(SettingsTab.allCases) { tab in
                    let selected = model.settingsTab == tab
                    Button { model.settingsTab = tab } label: {
                        HStack(spacing: 9) {
                            Image(systemName: tab.symbol).font(.system(size: 12, weight: .semibold)).frame(width: 18)
                                .foregroundStyle(selected ? Color.white : Color.white.opacity(0.6))
                            Text(tab.title).font(.system(size: 13, weight: selected ? .semibold : .regular))
                            Spacer()
                        }
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(selected ? Brand.red.opacity(0.85) : .clear))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
            .padding(.horizontal, 10)
            .frame(width: 180)
            .background(Color.black.opacity(0.18))

            ScrollView {
                VStack(alignment: .leading, spacing: Space.md) {
                    Text(model.settingsTab.title).font(.system(size: 22, weight: .bold))
                    switch model.settingsTab {
                    case .general: GeneralSettings()
                    case .generation: GenerationSettingsPage()
                    case .models: ModelsSettings()
                    case .update: UpdateSettings()
                    }
                }
                .padding(.horizontal, 26)
                .padding(.top, 40)
                .padding(.bottom, 26)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollEdgeEffectHidden(true, for: .top)
        }
        .frame(width: 780, height: 600)
        .glassWindow()
        .noInitialFocus()
    }
}

/// The Settings tabs. Snapshot mode walks through every case.
enum SettingsTab: String, CaseIterable, Identifiable {
    case general, generation, models, update

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: L("General", "Genel")
        case .generation: L("Generation", "Üretim")
        case .models: L("Models", "Modeller")
        case .update: L("Update", "Güncelleme")
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .generation: "slider.horizontal.3"
        case .models: "cpu"
        case .update: "arrow.triangle.2.circlepath"
        }
    }
}

// MARK: Genel: engine, folders, import (S-019)

private struct GeneralSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Panel {
            SettingRow(L("Voice engine", "Ses motoru")) { value(model.engineVersion.isEmpty ? "—" : model.engineVersion) }
            SettingRow(L("Device", "Cihaz")) { value(model.deviceName.isEmpty ? "—" : model.deviceName) }
            Divider().opacity(0.3)
            pathRow(L("Data folder", "Veri klasörü"), Paths.data)
            pathRow(L("Models", "Modeller"), Paths.models)
            pathRow(L("Engine log", "Motor günlüğü"), Paths.log)
        }
        Panel {
            SettingRow(L("Language", "Dil"), note: L("The language of the app.", "Uygulamanın dili.")) {
                GlassPicker(choices: Language.allCases.map { Choice(id: $0.rawValue, name: $0.name) },
                            selection: Binding(get: { Language.current.rawValue },
                                               set: { if let l = Language(rawValue: $0) { model.setLanguage(l) } }))
                    .frame(width: 160)
            }
        }
        Panel {
            SettingRow(L("Import from an old folder", "Eski klasörden içe aktar"),
                       note: L("Choose the Python version's folder; voices, texts and generations are copied here. Nothing existing is overwritten.", "Python sürümünün klasörünü seç; sesler, metinler ve üretimler buraya kopyalanır. Var olanların üzerine yazılmaz.")) {
                Button(L("Choose folder…", "Klasör seç…")) { model.chooseImportFolder() }
                    .buttonStyle(GlassButtonStyle())
                    .disabled(model.phase != .ready || model.importing)
            }
            if model.importing || !model.importNote.isEmpty {
                HStack(spacing: 6) {
                    if model.importing { ProgressView().controlSize(.small) }
                    Text(model.importing ? L("Importing…", "Aktarılıyor…") : model.importNote)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.8))
                }
            }
        }
    }

    private func value(_ s: String) -> some View {
        Text(s).font(.system(size: 12)).foregroundStyle(.white.opacity(0.65))
    }

    private func pathRow(_ title: String, _ url: URL) -> some View {
        SettingRow(title) {
            Text(url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
                .lineLimit(1).truncationMode(.middle)
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } label: { Image(systemName: "folder") }
            .buttonStyle(.plain)
            .foregroundStyle(.white.opacity(0.7))
            .help(L("Show in Finder", "Finder'da göster"))
        }
    }
}

// MARK: Üretim (S-017)

private struct GenerationSettingsPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Panel {
            slider(L("Emotion strength", "Duygu yoğunluğu"), note: L("A higher value reads with more feeling. No effect on the Turbo model.", "Yüksek değer daha coşkulu okur. Turbo modelde etkisiz."),
                   value: $model.settings.exaggeration, range: 0.25...2, digits: 2)
            slider(L("Tempo", "Tempo"), note: L("A lower value is slower and more careful, a higher value flows more.", "Düşük değer daha yavaş ve özenli, yüksek değer daha akıcı."),
                   value: $model.settings.cfg, range: 0...1, digits: 2)
            slider(L("Variety", "Çeşitlilik"), note: L("A lower value sounds alike each time, a higher value is livelier and more varied.", "Düşük değer her seferinde benzer, yüksek değer daha canlı ve değişken."),
                   value: $model.settings.temperature, range: 0.05...2, digits: 2)
            SettingRow(L("Seed", "Seed"), note: L("0 gives a different result each time; a fixed number gives the same result.", "0 her seferinde farklı sonuç; sabit bir sayı aynı sonucu verir.")) {
                NumberField(value: $model.settings.seed, range: 0...999_999)
                    .onChange(of: model.settings.seed) { model.settingsChanged() }
            }
        }
        Panel {
            intSlider(L("Part length", "Parça uzunluğu"), unit: L("characters", "karakter"), note: L("The text is split into parts of this length.", "Metin bu uzunlukta parçalara bölünür."),
                      value: $model.settings.maxChars, range: 100...500, step: 10)
            intSlider(L("Between sentences", "Cümle arası"), unit: "ms", note: nil, value: $model.settings.pauseSentence, range: 0...1000, step: 10)
            intSlider(L("Between paragraphs", "Paragraf arası"), unit: "ms", note: nil, value: $model.settings.pausePara, range: 0...2000, step: 10)
            intSlider(L("Long pause", "Uzun duraklama"), unit: "ms", note: L("A double blank line and a [beat] line.", "Çift boş satır ve [beat] satırı."), value: $model.settings.pauseLong,
                      range: 0...4000, step: 50)
            SettingRow(L("Skip # headings", "# başlıklarını okuma"), note: L("Lines that start with # are not read.", "# ile başlayan satırlar seslendirilmez.")) {
                BrandToggle(isOn: $model.settings.skipHeadings)
                    .onChange(of: model.settings.skipHeadings) { model.settingsChanged() }
            }
            SettingRow(L("Merge when finished", "Bitince kendiliğinden birleştir"),
                       note: L("When off, parts wait on the Parts page; you listen, fix them, then press Merge.", "Kapalıyken parçalar Parçalar sayfasında bekler; dinleyip düzelttikten sonra Birleştir'e basarsın.")) {
                BrandToggle(isOn: $model.settings.autoMerge)
                    .onChange(of: model.settings.autoMerge) { model.settingsChanged() }
            }
        }
        HStack {
            Text(L("Settings apply to the next generation.", "Ayarlar bir sonraki seslendirmede kullanılır.")).font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
            Spacer()
            Button(L("Defaults", "Varsayılanlar")) { model.resetSettings() }
                .buttonStyle(GlassButtonStyle())
                .disabled(model.settings == GenerationSettings())
        }
    }

    private func slider(_ title: String, note: String?, value: Binding<Double>, range: ClosedRange<Double>, digits: Int) -> some View {
        SettingRow(title, note: note) {
            BrandSlider(value: value, range: range).frame(width: 160, height: 20)
                .onChange(of: value.wrappedValue) { model.settingsChanged() }
            Text(Format.decimal(value.wrappedValue, digits: digits))
                .font(.system(size: 12, weight: .semibold)).monospacedDigit().frame(width: 40, alignment: .trailing)
        }
    }

    private func intSlider(_ title: String, unit: String, note: String?, value: Binding<Int>, range: ClosedRange<Int>, step: Int) -> some View {
        let d = Binding<Double>(get: { Double(value.wrappedValue) },
                                set: { value.wrappedValue = (Int($0.rounded()) / step) * step })
        return SettingRow(title, note: note) {
            BrandSlider(value: d, range: Double(range.lowerBound)...Double(range.upperBound)).frame(width: 160, height: 20)
                .onChange(of: value.wrappedValue) { model.settingsChanged() }
            Text(Format.integer(value.wrappedValue) + " " + unit)
                .font(.system(size: 12, weight: .semibold)).monospacedDigit().frame(width: 104, alignment: .trailing)
        }
    }
}

// MARK: Modeller (S-018)

private struct ModelsSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Panel {
            ForEach(Array(model.models.enumerated()), id: \.element.id) { i, m in
                if i > 0 { Divider().opacity(0.3) }
                row(m)
            }
            if model.models.isEmpty {
                Text(L("Models are listed here once the voice engine is ready.", "Ses motoru hazır olunca modeller burada listelenir.")).font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
            }
        }
        Text(L("Models are downloaded once; after that, generating works offline. A download that stops keeps its finished files.", "Modeller bir kez indirilir; sonra seslendirme internetsiz çalışır. Yarım kalan indirmede tamamlanan dosyalar korunur."))
            .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
            .fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ m: ModelStatus) -> some View {
        let d = model.download?.kind == m.kind ? model.download : nil
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: Space.md) {
                Image(systemName: m.downloaded ? "checkmark.circle.fill" : "arrow.down.circle")
                    .font(.system(size: 16))
                    .foregroundStyle(m.downloaded ? Color.green : Color.white.opacity(0.5))
                VStack(alignment: .leading, spacing: 2) {
                    Text(m.name).font(.system(size: 13, weight: .semibold))
                    Text(status(m, d)).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).monospacedDigit()
                }
                Spacer()
                if let d, d.running {
                    Button(L("Stop", "Durdur")) { model.stopDownload() }.buttonStyle(GlassButtonStyle())
                } else if !m.downloaded {
                    Button(m.bytesOnDisk > 0 || d?.stopped == true ? L("Resume", "Sürdür") : L("Download", "İndir")) {
                        if d != nil { model.startDownload() } else { model.downloadModel(m) }
                    }
                    .buttonStyle(BrandButtonStyle())
                    .disabled(model.isBusy || model.phase != .ready)
                    .opacity(model.isBusy || model.phase != .ready ? 0.45 : 1)
                }
            }
            if let d, d.started {
                BrandProgress(value: d.fraction)
                if let e = d.error {
                    Text(e).font(.system(size: 11)).foregroundStyle(Color(red: 1, green: 0.55, blue: 0.5))
                }
            }
        }
    }

    /// "İndirildi · 3,2 GB", "İndirilmedi · yaklaşık 4,0 GB", "İniyor · 1,2 / 4,0 GB · 2,4 MB/sn"
    private func status(_ m: ModelStatus, _ d: Download?) -> String {
        if let d, d.running {
            return ([L("Downloading · ", "İniyor · ") + Format.download(d.downloaded, of: d.total)] + [d.speed.map { Format.speed($0) }].compactMap { $0 })
                .joined(separator: " · ")
        }
        if m.downloaded { return L("Downloaded · \(Format.size(m.bytesOnDisk))", "İndirildi · \(Format.size(m.bytesOnDisk))") }
        if m.bytesOnDisk > 0 { return L("Incomplete · \(Format.download(m.bytesOnDisk, of: m.approxBytes))", "Yarım kaldı · \(Format.download(m.bytesOnDisk, of: m.approxBytes))") }
        return L("Not downloaded · about \(Format.size(m.approxBytes))", "İndirilmedi · yaklaşık \(Format.size(m.approxBytes))")
    }
}

// MARK: Shared rows

/// Title and note on the left, controls on the right.
struct SettingRow<Content: View>: View {
    let title: String
    var note: String?
    @ViewBuilder let content: Content

    init(_ title: String, note: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.note = note
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .center, spacing: Space.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium))
                if let note {
                    Text(note).font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: Space.md)
            content
        }
    }
}

/// Missing's slider: thin red track, white knob.
struct BrandSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var knob: CGFloat = 16

    var body: some View {
        GeometryReader { g in
            let w = max(1, g.size.width - knob)
            let f = (min(max(value, range.lowerBound), range.upperBound) - range.lowerBound) / (range.upperBound - range.lowerBound)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.18)).frame(height: 3)
                Capsule().fill(Brand.red).frame(width: knob / 2 + w * f, height: 3)
                Circle().fill(.white)
                    .shadow(color: .black.opacity(0.3), radius: 1.5, y: 0.5)
                    .frame(width: knob, height: knob)
                    .offset(x: w * f)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { d in
                let t = min(max((d.location.x - knob / 2) / w, 0), 1)
                value = range.lowerBound + t * (range.upperBound - range.lowerBound)
            })
        }
    }
}

/// A small number field in the glass look.
struct NumberField: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    @State private var text = ""

    var body: some View {
        TextField("", text: $text)
            .textFieldStyle(.plain)
            .font(.system(size: 12.5)).monospacedDigit()
            .multilineTextAlignment(.trailing)
            .padding(.horizontal, 8)
            .frame(width: 90, height: 26)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.10), lineWidth: 1))
            .onAppear { text = "\(value)" }
            .onChange(of: value) { if Int(text) != value { text = "\(value)" } }
            .onChange(of: text) {
                let digits = text.filter(\.isNumber)
                if digits != text { text = digits; return }
                value = min(max(Int(digits) ?? 0, range.lowerBound), range.upperBound)
            }
    }
}
