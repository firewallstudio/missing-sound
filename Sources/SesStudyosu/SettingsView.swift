import AppKit
import SwiftUI

/// The Settings window (Command-Comma). M4 adds Üretim, Modeller and Güncelleme;
/// for now one tab shows the engine and where the data lives.
struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Genel").font(.system(size: 22, weight: .bold))
            Panel {
                row("Ses motoru", model.engineVersion.isEmpty ? "—" : model.engineVersion)
                row("Cihaz", model.deviceName.isEmpty ? "—" : model.deviceName)
                Divider().opacity(0.3)
                pathRow("Veri klasörü", Paths.data)
                pathRow("Modeller", Paths.models)
                pathRow("Motor günlüğü", Paths.log)
            }
        }
        .padding(.horizontal, 26)
        .padding(.top, 40)
        .padding(.bottom, 26)
        .frame(width: 560)
        .glassWindow()
        .noInitialFocus()
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.system(size: 13, weight: .medium))
            Spacer()
            Text(value).font(.system(size: 12)).foregroundStyle(.white.opacity(0.65))
        }
    }

    private func pathRow(_ title: String, _ url: URL) -> some View {
        HStack {
            Text(title).font(.system(size: 13, weight: .medium))
            Spacer()
            Text(url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
                .lineLimit(1).truncationMode(.middle)
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } label: { Image(systemName: "folder") }
            .buttonStyle(.plain)
            .foregroundStyle(.white.opacity(0.7))
            .help("Finder'da göster")
        }
    }
}

/// The Settings tabs. Snapshot mode walks through every case.
enum SettingsTab: String, CaseIterable, Identifiable {
    case general

    var id: String { rawValue }
}
