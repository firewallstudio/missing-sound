import SwiftUI
import SesStudyosuKit

/// The main window: setup screen until the engine runs, then sidebar and pages.
struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        @Bindable var model = model
        ZStack {
            switch model.phase {
            case .setup:
                SetupView()
            case .failed(let message):
                FailedView(message: message)
            case .starting, .ready:
                shell
            }
            if let d = model.download, !d.started { DownloadOverlay() }
            if model.voiceForm != nil { VoiceFormOverlay() }
            if model.updater.showPopup { UpdateOverlay() }
        }
        .frame(minWidth: 860, minHeight: 600)
        .glassWindow()
        .alert(L("Could not generate", "Seslendirme yapılamadı"), isPresented: Binding(get: { model.alert != nil }, set: { if !$0 { model.alert = nil } })) {
            Button(L("OK", "Tamam"), role: .cancel) { model.alert = nil }
        } message: {
            Text(model.alert ?? "")
        }
        .task {
            if Snapshot.requested {
                Snapshot.runIfRequested(model: model, openSettings: openSettings)
            } else if SelfTest.requested {
                SelfTest.runIfRequested(model: model)
            } else {
                model.updater.start()
                Notifier.setUp()
                await model.launch()
            }
        }
    }

    private var shell: some View {
        HStack(spacing: 0) {
            Sidebar()
            Divider().opacity(0.3)
            VStack(spacing: 0) {
                Group {
                    switch model.page {
                    case .generate: GenerateView()
                    case .voices: VoicesView()
                    case .parts: PartsView()
                    case .history: HistoryView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                if model.player.entry != nil {
                    PlayerBar()
                }
            }
        }
    }
}

/// Missing's settings sidebar: app name, pages with a red pill, status at the bottom.
struct Sidebar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: Space.sm) {
                Image(systemName: "waveform")
                    .font(.system(size: 12, weight: .bold))
                    .frame(width: 24, height: 24)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Brand.red))
                Text("Missing Sound").font(.system(size: 15, weight: .bold))
            }
            .padding(.horizontal, 10)
            .padding(.top, 40)
            .padding(.bottom, 14)
            ForEach(SidebarPage.allCases) { item($0) }
            Spacer()
            if model.updater.isBusy {
                UpdatePanel().padding(.bottom, Space.sm)
            }
            if let d = model.download, d.started {
                DownloadPanel(download: d).padding(.bottom, Space.sm)
            }
            bottomRows
            status
        }
        .padding(.horizontal, 10)
        .frame(width: 210)
        .background(Color.black.opacity(0.18))
    }

    private func item(_ p: SidebarPage) -> some View {
        row(p.title, symbol: p.symbol, selected: model.page == p) { model.page = p } trailing: {
            if p == .generate, model.isGenerating {
                ProgressView().controlSize(.mini)
            } else if p == .parts, let w = model.work, w.merged.isEmpty, w.total > 0 {
                // Parts that wait to be merged
                Text("\(w.ready)/\(w.total)").font(.system(size: 10.5)).monospacedDigit()
                    .foregroundStyle(.white.opacity(model.page == p ? 0.9 : 0.45))
            }
        }
    }

    /// A sidebar row: page items on top, Ayarlar and Güncelleme at the bottom.
    private func row<T: View>(_ title: String, symbol: String, selected: Bool = false, action: @escaping () -> Void,
                              @ViewBuilder trailing: () -> T) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 18)
                    .foregroundStyle(selected ? Color.white : Color.white.opacity(0.6))
                Text(title).font(.system(size: 13, weight: selected ? .semibold : .regular)).lineLimit(1)
                Spacer()
                trailing()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(selected ? Brand.red.opacity(0.85) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white.opacity(selected ? 1 : 0.85))
    }

    /// Bottom-left: Ayarlar and Güncelleme (S-020).
    private var bottomRows: some View {
        let u = model.updater
        return VStack(spacing: 2) {
            row(L("Settings", "Ayarlar"), symbol: "gearshape", action: { openSettings() }) {
                Text("⌘,").font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.35))
            }
            .help(L("Settings (Command-Comma)", "Ayarlar (Komut-Virgül)"))
            row(L("Update", "Güncelleme"), symbol: "arrow.triangle.2.circlepath", action: { model.checkForUpdates() }) {
                switch u.state {
                case .available:
                    Text(L("New \(u.latest?.version ?? "")", "Yeni \(u.latest?.version ?? "")"))
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Brand.red))
                case .checking:
                    ProgressView().controlSize(.mini)
                default:
                    Text(u.currentVersion).font(.system(size: 10.5)).monospacedDigit().foregroundStyle(.white.opacity(0.4))
                }
            }
            .help(u.state == .available ? L("Show the new version", "Yeni sürümü göster") : L("Check for updates", "Güncellemeleri denetle"))
            .disabled(u.isBusy)
        }
        .padding(.bottom, Space.sm)
    }

    private var status: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(model.phase == .ready ? Color.green : Color.orange)
                .frame(width: 7, height: 7)
            Text(model.statusLine)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(2)
        }
        .padding(.horizontal, 10)
        .padding(.bottom, Space.lg)
        .help(model.engineVersion.isEmpty ? "" : L("Voice engine \(model.engineVersion)", "Ses motoru \(model.engineVersion)"))
    }
}

/// The engine died twice or could not start.
struct FailedView: View {
    @Environment(AppModel.self) private var model
    let message: String

    var body: some View {
        VStack(spacing: Space.lg) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 34)).foregroundStyle(Brand.red)
            Text(L("The voice engine is not running", "Ses motoru çalışmıyor")).font(.system(size: 20, weight: .bold))
            Text(message).font(.system(size: 12)).foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center).textSelection(.enabled)
            Button(L("Restart", "Yeniden başlat")) { Task { await model.startEngine() } }
                .buttonStyle(BrandButtonStyle())
        }
        .frame(maxWidth: 460)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
