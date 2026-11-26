import Cocoa

@NSApplicationMain
class AppDelegate: NSObject, NSApplicationDelegate {
    @IBOutlet weak var popover: NSPopover!
    private var statusItem: NSStatusItem!

    override func awakeFromNib() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = #imageLiteral(resourceName: "StatusBarIcon")
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.sendAction(on: .leftMouseUp)
        }
        popover.behavior = .transient
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        do {
            try LaunchAtLogin.setEnabled(SharedPreferences.bool(forKey: SharedPreferences.Key.WillLaunchOnSystemStartup))
        } catch {
            NSLog("Unable to update launch at login: %@", error.localizedDescription)
        }
    }

    @objc private func togglePopover(_ sender: Any?) {
        if popover.isShown {
            popover.performClose(sender)
        } else if let button = statusItem.button {
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }
}
