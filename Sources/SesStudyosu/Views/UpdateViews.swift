import SwiftUI
import SesStudyosuKit

/// "Güncellemeleri Denetle…" and the automatic check's result, inside the window (S-020).
struct UpdateOverlay: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let u = model.updater
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea().onTapGesture { if u.state != .checking { u.showPopup = false } }
            VStack(alignment: .leading, spacing: Space.lg) {
                HStack(spacing: Space.md) {
                    Image(systemName: icon(u.state))
                        .font(.system(size: 15, weight: .bold))
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(u.state == .available ? AnyShapeStyle(Brand.red) : AnyShapeStyle(Color.white.opacity(0.14))))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title(u)).font(.system(size: 15, weight: .bold))
                        Text("Bu Mac'teki sürüm: \(u.currentVersion)").font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
                    }
                    Spacer()
                    if u.state == .checking { ProgressView().controlSize(.small) }
                }
                if u.state == .available, let notes = u.latest?.notes, !notes.isEmpty {
                    Text(notes).font(.system(size: 12)).foregroundStyle(.white.opacity(0.8))
                        .lineLimit(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(Space.sm)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.06)))
                }
                if case .failed(let e) = u.state {
                    Label(e, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 12)).foregroundStyle(Color(red: 1, green: 0.55, blue: 0.5))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if u.state == .available {
                    Text("Seslerin, üretimlerin ve modellerin yerinde kalır. Uygulama kapanıp yeni sürümle açılır.")
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: Space.sm) {
                    Spacer()
                    Button(u.state == .available ? "Sonra" : "Kapat") { u.showPopup = false }
                        .buttonStyle(GlassButtonStyle())
                        .keyboardShortcut(.cancelAction)
                    if u.state == .available {
                        Button("Yükle ve yeniden aç") { model.installUpdate() }
                            .buttonStyle(BrandButtonStyle())
                            .keyboardShortcut(.defaultAction)
                            .disabled(model.isBusy)
                            .opacity(model.isBusy ? 0.45 : 1)
                            .help(model.isBusy ? "Süren seslendirme ya da indirme bitince yükle" : "")
                    }
                }
            }
            .padding(Space.xxl)
            .frame(width: 440)
            .darkGlass(radius: 22)
            .shadow(color: .black.opacity(0.4), radius: 20, y: 8)
        }
    }

    private func icon(_ s: Updater.State) -> String {
        switch s {
        case .available: "arrow.down"
        case .upToDate: "checkmark"
        case .failed: "exclamationmark"
        default: "arrow.triangle.2.circlepath"
        }
    }

    private func title(_ u: Updater) -> String {
        switch u.state {
        case .checking: "Güncelleme denetleniyor…"
        case .available: "Yeni sürüm hazır: \(u.latest?.version ?? "")"
        case .upToDate: "Missing Sound güncel"
        case .failed: "Denetlenemedi"
        case .downloading, .installing: "Güncelleniyor…"
        case .idle: "Güncellemeler"
        }
    }
}

/// Settings > Güncelleme.
struct UpdateSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var u = model.updater
        Panel {
            SettingRow("Bu sürüm") {
                Text(u.currentVersion).font(.system(size: 12, weight: .semibold)).monospacedDigit()
            }
            SettingRow("Otomatik denetle", note: "Açılışta ve 6 saatte bir GitHub'daki son sürüme bakar.") {
                BrandToggle(isOn: $u.autoCheck)
            }
            Divider().opacity(0.3)
            SettingRow(status(u), note: u.lastCheck.map { "Son denetim: \($0.formatted(date: .abbreviated, time: .shortened))" }) {
                if u.state == .available {
                    Button("Yükle ve yeniden aç") { model.installUpdate() }
                        .buttonStyle(BrandButtonStyle())
                        .disabled(model.isBusy)
                        .opacity(model.isBusy ? 0.45 : 1)
                        .help(model.isBusy ? "Süren seslendirme ya da indirme bitince yükle" : "")
                } else {
                    Button("Şimdi denetle") { Task { await u.check(userInitiated: true) } }
                        .buttonStyle(GlassButtonStyle())
                        .disabled(u.state == .checking || u.isBusy)
                }
            }
            if u.state == .available, let notes = u.latest?.notes, !notes.isEmpty {
                Text(notes).font(.system(size: 12)).foregroundStyle(.white.opacity(0.75))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            if case .failed(let e) = u.state {
                Text(e).font(.system(size: 11.5)).foregroundStyle(Color(red: 1, green: 0.55, blue: 0.5))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        Text("Güncelleme yalnızca firewallstudio sertifikasıyla imzalı paketse kurulur. Sesler, üretimler ve modeller Application Support'ta durur; güncelleme onlara dokunmaz.")
            .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
            .fixedSize(horizontal: false, vertical: true)
    }

    private func status(_ u: Updater) -> String {
        switch u.state {
        case .idle: "Henüz denetlenmedi"
        case .checking: "Denetleniyor…"
        case .upToDate: "Güncel"
        case .available: "Yeni sürüm: \(u.latest?.version ?? "")"
        case .downloading: "İndiriliyor…"
        case .installing: "Kuruluyor…"
        case .failed: "Denetlenemedi"
        }
    }
}

/// The update download in the sidebar, bottom-left.
struct UpdatePanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let u = model.updater
        let fraction = u.total > 0 ? Double(u.downloaded) / Double(u.total) : 0
        TransferPanel(
            title: u.state == .installing ? "Kuruluyor…" : "Sürüm \(u.latest?.version ?? "") iniyor",
            fraction: u.state == .installing ? 1 : fraction,
            amount: u.total > 0 ? "\(Format.size(u.downloaded)) / \(Format.size(u.total)) · %\(Int((fraction * 100).rounded(.down)))"
                                : "Bağlanıyor…",
            note: u.state == .installing ? "İmza doğrulanıyor, birazdan yeniden açılır"
                : u.speed.map { [Format.speed($0), Format.remaining(u.remaining)].compactMap { $0 }.joined(separator: " · ") },
            running: true,
            onStop: u.state == .downloading ? { u.cancelDownload() } : nil
        )
    }
}
