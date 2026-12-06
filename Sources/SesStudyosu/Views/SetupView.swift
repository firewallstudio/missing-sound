import SwiftUI
import SesStudyosuKit

/// First launch: installs uv, Python and the packages with bootstrap.sh (S-002).
struct SetupView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let setup = model.setup
        VStack(alignment: .leading, spacing: Space.lg) {
            HStack(spacing: Space.md) {
                Image(systemName: "waveform")
                    .font(.system(size: 20, weight: .bold))
                    .frame(width: 44, height: 44)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Brand.red))
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Setting up Missing Sound", "Missing Sound hazırlanıyor")).font(.system(size: 20, weight: .bold))
                    Text(L("On first launch the voice engine's packages are downloaded. It takes a few minutes, depending on your connection; no Terminal needed.", "İlk açılışta ses motorunun paketleri indirilir. Bağlantı hızına göre birkaç dakika sürer; Terminal gerekmez."))
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.6))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Panel {
                ForEach(SetupStepID.allCases, id: \.self) { step in
                    row(step, setup)
                }
            }
            if let error = setup.error {
                VStack(alignment: .leading, spacing: Space.sm) {
                    Label(error.message, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(red: 1, green: 0.55, blue: 0.5))
                        .textSelection(.enabled)
                    Button(L("Try again", "Tekrar dene")) { model.retrySetup() }
                        .buttonStyle(BrandButtonStyle())
                }
            }
        }
        .padding(Space.section)
        .frame(width: 560)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func row(_ step: SetupStepID, _ setup: SetupProgress) -> some View {
        let state = setup.states[step] ?? .waiting
        return HStack(alignment: .top, spacing: Space.md) {
            icon(state).frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(step.title)
                    .font(.system(size: 13, weight: state == .running ? .semibold : .medium))
                    .foregroundStyle(.white.opacity(state == .waiting ? 0.45 : 1))
                if let msg = setup.messages[step], !msg.isEmpty, state != .waiting {
                    Text(msg).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(2)
                }
                if step == .deps, state == .running {
                    if let f = setup.packages.fraction {
                        BrandProgress(value: f).padding(.top, 4)
                        Text([setup.packages.summary, model.setupSpeed.flatMap { $0 > 0 ? Format.speed($0) : nil }]
                            .compactMap { $0 }.joined(separator: " · "))
                            .font(.system(size: 11.5, weight: .semibold)).monospacedDigit()
                    }
                    let names = setup.packages.downloading
                    Text(names.isEmpty ? setup.lastLog : L("Downloading: ", "İniyor: ") + names.prefix(4).joined(separator: ", ") + (names.count > 4 ? L(" and \(names.count - 4) more", " ve \(names.count - 4) paket daha") : ""))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.45))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func icon(_ state: SetupStepState) -> some View {
        switch state {
        case .waiting:
            Image(systemName: "circle").foregroundStyle(.white.opacity(0.3))
        case .running:
            ProgressView().controlSize(.small)
        case .done:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.green)
        case .failed:
            Image(systemName: "xmark.circle.fill").foregroundStyle(Brand.red)
        }
    }
}
