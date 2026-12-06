import SwiftUI
import SesStudyosuKit

/// A download in progress, bottom-left in the sidebar: what, how much, how fast, how long.
/// Used for models (S-003) and app updates (S-020).
struct TransferPanel: View {
    let title: String
    let fraction: Double
    /// "1.2 / 3.8 GB · 2.4 MB/s"
    let amount: String
    /// Time left, an error, or a note.
    let note: String?
    var isError = false
    let running: Bool
    var onStop: (() -> Void)?
    var onResume: (() -> Void)?
    var onClose: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: running ? "arrow.down.circle.fill" : "pause.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(Brand.red)
                Text(title).font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
                if running, let onStop {
                    iconButton("pause.fill", help: L("Stop the download", "İndirmeyi durdur"), action: onStop)
                } else if !running, let onResume {
                    iconButton("play.fill", help: L("Resume the download", "İndirmeyi sürdür"), action: onResume)
                }
                if !running, let onClose {
                    iconButton("xmark", help: L("Close", "Kapat"), action: onClose)
                }
            }
            BrandProgress(value: fraction)
            Text(amount)
                .font(.system(size: 10.5, weight: .medium)).monospacedDigit()
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(1)
            if let note {
                Text(note)
                    .font(.system(size: 10))
                    .foregroundStyle(isError ? Color(red: 1, green: 0.55, blue: 0.5) : .white.opacity(0.55))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.10), lineWidth: 1))
    }

    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .frame(width: 20, height: 20)
                .background(Circle().fill(.white.opacity(0.12)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

/// The model download as a TransferPanel.
struct DownloadPanel: View {
    @Environment(AppModel.self) private var model
    let download: Download

    var body: some View {
        let d = download
        TransferPanel(
            title: d.running ? d.name : d.error != nil ? L("Download interrupted", "İndirme kesildi") : L("Download stopped", "İndirme durdu"),
            fraction: d.fraction,
            amount: Format.download(d.downloaded, of: d.total) + " · " + Format.percent(d.fraction),
            note: d.error ?? (d.running ? live(d) : L("Resume to continue where it stopped", "Sürdürünce kaldığı yerden devam eder")),
            isError: d.error != nil,
            running: d.running,
            onStop: { model.stopDownload() },
            onResume: { model.startDownload() },
            onClose: { model.closeDownload() }
        )
    }

    /// "2.4 MB/s · About 4 min left"
    private func live(_ d: Download) -> String {
        guard let speed = d.speed else { return L("Measuring speed…", "Hız ölçülüyor…") }
        guard speed >= 1_000 else { return L("Waiting for the connection…", "Bağlantı bekleniyor…") }
        return [Format.speed(speed), Format.remaining(d.remaining)].compactMap { $0 }.joined(separator: " · ")
    }
}
