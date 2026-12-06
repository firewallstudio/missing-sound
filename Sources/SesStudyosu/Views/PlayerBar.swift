import AppKit
import SwiftUI
import SesStudyosuKit

/// Plays the selected generation: play/pause, scrubber, "1:23 / 24:05" (S-006).
struct PlayerBar: View {
    @Environment(AppModel.self) private var model
    @State private var scrubbing: Double?

    var body: some View {
        let p = model.player
        HStack(spacing: Space.md) {
            Button { p.toggle() } label: {
                Image(systemName: p.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 14, weight: .bold))
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Brand.red))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(p.isPlaying ? L("Pause (Space)", "Duraklat (Boşluk)") : L("Play (Space)", "Oynat (Boşluk)"))

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(p.entry?.title ?? "").font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                    Spacer()
                    Text(Format.position(scrubbing ?? p.current, of: p.duration))
                        .font(.system(size: 11.5, weight: .medium)).monospacedDigit()
                        .foregroundStyle(.white.opacity(0.7))
                }
                Slider(value: Binding(get: { scrubbing ?? p.current }, set: { scrubbing = $0 }),
                       in: 0...max(p.duration, 0.1)) { editing in
                    if !editing, let s = scrubbing {
                        p.seek(to: s)
                        scrubbing = nil
                    }
                }
                .controlSize(.small)
            }

            if let e = p.entry {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: e.path)])
                } label: {
                    Image(systemName: "folder").font(.system(size: 13, weight: .semibold))
                }
                .buttonStyle(GlassButtonStyle())
                .help(L("Show in Finder", "Finder'da göster"))
            }
        }
        .padding(.horizontal, Space.lg)
        .padding(.vertical, 10)
        .darkGlass(radius: 18)
        .padding(.horizontal, Space.lg)
        .padding(.bottom, Space.lg)
    }
}

/// Space plays and pauses unless a text field has focus (S-006).
enum SpaceKey {
    private nonisolated(unsafe) static var monitor: Any?

    static func install(_ model: AppModel) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 49, event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty,
                  model.player.entry != nil else { return event }
            if NSApp.keyWindow?.firstResponder is NSText { return event }
            model.player.toggle()
            return nil
        }
    }
}
