import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var status: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status?.button?.image = NSImage(systemSymbolName: "play.rectangle", accessibilityDescription: "Motion")
        let menu = NSMenu()
        menu.addItem(withTitle: "Quit Motion", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        status?.menu = menu
    }
}
