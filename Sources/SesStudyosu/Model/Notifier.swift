import AppKit
import UserNotifications
import SesStudyosuKit

/// S-022: progress on the Dock icon while generating, a notification when it ends in the background.
enum Notifier {
    private static let handler = NotificationHandler()

    /// Asks for permission the first time; clicking a notification opens Geçmiş.
    static func setUp() {
        let center = UNUserNotificationCenter.current()
        center.delegate = handler
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// 0...1 shows a bar on the Dock icon; nil removes it.
    static func dock(_ fraction: Double?) {
        let tile = NSApp.dockTile
        if let fraction {
            let view = (tile.contentView as? DockProgressView) ?? DockProgressView()
            view.fraction = fraction
            tile.contentView = view
        } else {
            tile.contentView = nil
        }
        tile.display()
    }

    /// Only when the app is not in front: the user sees the result otherwise.
    static func generationFinished(project: String, seconds: Double, file: String) {
        guard !NSApp.isActive else { return }
        let content = UNMutableNotificationContent()
        content.title = L("Generation finished", "Seslendirme bitti")
        content.body = L("\(project) · \(Int((seconds / 60).rounded(.up))) min of audio ready.", "\(project) · \(Int((seconds / 60).rounded(.up))) dk ses hazır.")
        content.sound = .default
        content.userInfo = ["file": file]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: file, content: content, trigger: nil))
    }
}

extension Notifier {
    /// Parts are ready and wait on Parçalar (S-024). Clicking opens that page.
    static func partsFinished(title: String, ready: Int, total: Int) {
        guard !Snapshot.requested, !SelfTest.requested, !NSApp.isActive else { return }
        let content = UNMutableNotificationContent()
        content.title = ready == total ? L("Parts ready", "Parçalar hazır") : L("Parts finished, \(total - ready) missing", "Parçalar bitti, \(total - ready) eksik")
        content.body = L("\(title) · \(Format.parts(done: ready, total: total)). You can listen and merge.", "\(title) · \(ready) / \(total) parça. Dinleyip birleştirebilirsin.")
        content.sound = .default
        content.userInfo = ["page": "parts"]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "parts-\(title)", content: content, trigger: nil))
    }
}

nonisolated final class NotificationHandler: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let file = info["file"] as? String
        let parts = info["page"] as? String == "parts"
        await MainActor.run {
            let m = AppModel.shared
            m.page = parts ? .parts : .history
            if let file, let e = m.history.first(where: { $0.file == file }) { m.select(e) }
            NSApp.activate()
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [.banner, .sound] }
}

/// The app icon with a red progress bar along the bottom.
final class DockProgressView: NSView {
    var fraction: Double = 0 { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        NSApp.applicationIconImage?.draw(in: bounds)
        let bar = NSRect(x: bounds.width * 0.1, y: bounds.height * 0.08, width: bounds.width * 0.8, height: bounds.height * 0.11)
        NSColor.black.withAlphaComponent(0.6).setFill()
        NSBezierPath(roundedRect: bar, xRadius: bar.height / 2, yRadius: bar.height / 2).fill()
        let inset = bar.insetBy(dx: 3, dy: 3)
        let fill = NSRect(x: inset.minX, y: inset.minY, width: max(inset.height, inset.width * min(1, max(0, fraction))), height: inset.height)
        NSColor(red: 0.91, green: 0.0, blue: 0.01, alpha: 1).setFill()
        NSBezierPath(roundedRect: fill, xRadius: fill.height / 2, yRadius: fill.height / 2).fill()
    }
}
