import SwiftUI
import SesStudyosuKit

/// Model download, opened when "Seslendir" needs a model that is not on disk (S-003).
/// Drawn inside the window (not a sheet), so snapshots capture it.
struct DownloadOverlay: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let d = model.download {
            ZStack {
                Color.black.opacity(0.45).ignoresSafeArea().onTapGesture {}
                card(d)
                    .padding(Space.xxl)
                    .frame(width: 440)
                    .darkGlass(radius: 22)
                    .shadow(color: .black.opacity(0.4), radius: 20, y: 8)
            }
        }
    }

    private func card(_ d: Download) -> some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            HStack(spacing: Space.md) {
                Image(systemName: "arrow.down")
                    .font(.system(size: 15, weight: .bold))
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Brand.red))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(d)).font(.system(size: 15, weight: .bold))
                    Text(L("\(d.name) · about \(Format.size(d.total))", "\(d.name) · yaklaşık \(Format.size(d.total))"))
                        .font(.system(size: 12)).foregroundStyle(.white.opacity(0.65))
                }
            }
            if d.running || d.downloaded > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    BrandProgress(value: d.total > 0 ? Double(d.downloaded) / Double(d.total) : 0)
                    Text(Format.download(d.downloaded, of: d.total))
                        .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                }
            } else {
                Text(L("This model is not on your computer. It is downloaded once; after that, generating works offline.", "Bu model bilgisayarında yok. Bir kez indirilir; sonra üretim internetsiz çalışır."))
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let e = d.error {
                Label(e, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12)).foregroundStyle(Color(red: 1, green: 0.55, blue: 0.5))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if d.thenGenerate {
                Text(L("Generation starts by itself when the download finishes.", "İndirme bitince seslendirme kendiliğinden başlar."))
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
            }
            HStack(spacing: Space.sm) {
                Spacer()
                Button(L("Cancel", "Vazgeç")) { model.closeDownload() }
                    .buttonStyle(GlassButtonStyle())
                    .keyboardShortcut(.cancelAction)
                if d.running {
                    Button(L("Stop", "Durdur")) { model.stopDownload() }
                        .buttonStyle(BrandButtonStyle())
                } else {
                    Button(d.stopped || d.downloaded > 0 ? L("Resume", "Sürdür") : L("Download", "İndir")) { model.startDownload() }
                        .buttonStyle(BrandButtonStyle())
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
    }

    private func title(_ d: Download) -> String {
        if d.running { return L("Downloading the model", "Model indiriliyor") }
        if d.stopped { return L("Download stopped", "İndirme durduruldu") }
        return L("Download the model?", "Model indirilsin mi?")
    }
}
