// Missing'ten birebir alındı: firewallstudio/Missing@bc7c327 Sources/GlassUI.swift
// (GlassBlur, GlassStyle, GlassHostingView, SelectionLook, DarkGlass). Ses cihazı paneli ve HUD alınmadı.
import Cocoa
import SwiftUI

// MARK: - Ortak cam görünümü (⌘Tab paneliyle aynı tarif)
//
// blur (.hudWindow) + %30 siyah ton + üstten beyaz parlama + ince beyaz kenar

struct GlassBlur: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    /// Verilirse bulanıklık bu görünümle çizilir (ör. .aqua → açık/beyazımsı cam)
    var appearance: NSAppearance.Name? = nil

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        if let appearance { view.appearance = NSAppearance(named: appearance) }
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        if let appearance, view.appearance?.name != appearance { view.appearance = NSAppearance(named: appearance) }
    }
}

struct GlassStyle: ViewModifier {
    var radius: CGFloat
    var tint: Double = 0.30

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return content
            .background(
                LinearGradient(stops: [.init(color: .white.opacity(0.14), location: 0),
                                       .init(color: .white.opacity(0.03), location: 0.35),
                                       .init(color: .clear, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            )
            .background(Color.black.opacity(tint))
            .background(GlassBlur())
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(0.30), lineWidth: 1))
    }
}

extension View {
    func glass(radius: CGFloat, tint: Double = 0.30) -> some View {
        modifier(GlassStyle(radius: radius, tint: tint))
    }
}

/// Uygulama arka plandayken de ilk tıklamayı düğmelere ileten SwiftUI barındırıcı.
/// (Normal NSHostingView ilk tıklamayı sadece "pencereyi öne al" sayar; bizim uygulama hiç öne
/// gelmediği için her tıklama ilk tıklama olur ve fareyle hiçbir şey seçilemez.)
final class GlassHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Fare imlecinin bulunduğu ekran.
func screenUnderMouse() -> NSScreen? {
    let p = NSEvent.mouseLocation
    return NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } ?? NSScreen.main
}

/// Seçili öğe görünümü: ⌘Tab kartlarıyla aynı (parlak zemin + vurgu çerçevesi + ışıma).
struct SelectionLook: ViewModifier {
    var selected: Bool
    var radius: CGFloat = 14

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return content
            .background(shape.fill(.white.opacity(selected ? 0.22 : 0.06))
                .shadow(color: selected ? Color.accentColor.opacity(0.7) : .clear, radius: 10))
            .overlay(shape.strokeBorder(selected ? Color.accentColor : .white.opacity(0.10),
                                        lineWidth: selected ? 2.5 : 1))
    }
}

/// Koyu cam: ekran bölme çubuğu, alttaki bildirim ve önizlemelerin ortak görünümü
struct DarkGlass: ViewModifier {
    var radius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return content
            .background(LinearGradient(colors: [.white.opacity(0.10), .white.opacity(0.02)], startPoint: .top, endPoint: .bottom))
            .background(Color.black.opacity(0.38))
            .background(GlassBlur(material: .hudWindow, appearance: .darkAqua))
            .clipShape(shape)
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.32), .white.opacity(0.08), .white.opacity(0.16)],
                                                       startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }
}

extension View {
    func darkGlass(radius: CGFloat) -> some View { modifier(DarkGlass(radius: radius)) }
}

