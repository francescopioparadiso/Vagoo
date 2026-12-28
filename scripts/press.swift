// Presses a button of a simulator in its Device Hub window, which can stay behind the others: Open and Closed
// under an iPhone Duo, which simctl can't fold, or one in an alert on its screen. Needs Accessibility for the terminal.
//
// press <simulator name> <button> [seconds to wait for it, 20]
import AppKit
import ApplicationServices

let name = CommandLine.arguments[1], label = CommandLine.arguments[2]
let seconds = CommandLine.arguments.count > 3 ? Double(CommandLine.arguments[3])! : 20

func get(_ element: AXUIElement, _ attribute: String) -> AnyObject? {
    var value: AnyObject?
    AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
    return value
}

func find(_ element: AXUIElement) -> AXUIElement? {
    if get(element, "AXRole") as? String == "AXButton", get(element, "AXDescription") as? String == label { return element }
    for child in get(element, "AXChildren") as? [AXUIElement] ?? [] {
        if let found = find(child) { return found }
    }
    return nil
}

// Its window takes a few seconds to open.
let end = Date.now + seconds
repeat {
    if let hub = NSWorkspace.shared.runningApplications.first(where: { $0.bundleURL?.lastPathComponent == "DeviceHub.app" }) {
        let app = AXUIElementCreateApplication(hub.processIdentifier)
        // The main window too: the list has only those of the space on screen.
        let windows = (get(app, "AXWindows") as? [AXUIElement] ?? []) + [get(app, "AXMainWindow")].compactMap { $0 }.map { $0 as! AXUIElement }
        for window in windows where (get(window, "AXTitle") as? String ?? "").hasPrefix(name) {
            if let button = find(window), AXUIElementPerformAction(button, "AXPress" as CFString) == .success { exit(0) }
        }
    }
    if seconds > 0 { Thread.sleep(forTimeInterval: 0.5) }
} while Date.now < end
print("press: no \(label) button for \(name) in Device Hub")
exit(1)
