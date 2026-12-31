import AppKit
@preconcurrency import ApplicationServices

enum ScreenMirroring {
    static let menuExtraIdentifiers: Set<String> = ["com.apple.menuextra.airplay", "com.apple.menuextra.screen-mirroring"]
    static let moduleIdentifiers: Set<String> = ["controlcenter-screen-mirroring", "controlcenter-airplay"]
    static let expandedIdentifiers: Set<String> = ["screen-mirroring-device-list", "screen-mirroring-filtered-device-list"]

    @MainActor static func open(using menus: AppMenu) async throws {
        guard await menus.readMenuBarItems(requestingAccess: true) else {
            throw CommandFailure(message: "Allow StableBar in Accessibility to open Screen Mirroring.")
        }
        if let item = menus.menuBarItems.first(where: {
            ["com.apple.controlcenter", menuBarAgentID, "com.apple.systemuiserver"].contains($0.bundleID ?? "")
                && $0.identifier.map(menuExtraIdentifiers.contains) == true
        }) {
            menus.press(item.entry)
            return
        }
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.controlcenter").first?.processIdentifier else {
            throw CommandFailure(message: "macOS Control Center isn’t running.")
        }
        if try await pressModule(in: pid) { return }
        menus.toggleControlCenter()
        for _ in 0..<40 {
            try await Task.sleep(for: .milliseconds(50))
            try Task.checkCancellation()
            if try await pressModule(in: pid) { return }
        }
        throw CommandFailure(message: "Screen Mirroring wasn’t found in Control Center. Open Displays settings instead.")
    }

    private static func pressModule(in pid: pid_t) async throws -> Bool {
        try await BlockingWork.run {
            let application = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(application, 0.3)
            func read(_ name: String, _ element: AXUIElement) -> CFTypeRef? {
                var value: CFTypeRef?
                return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
            }
            let windows = read(kAXWindowsAttribute, application) as? [AXUIElement] ?? []
            let identifier: (AXUIElement) -> String? = { read(kAXIdentifierAttribute, $0) as? String }
            let children: (AXUIElement) -> [AXUIElement] = { read(kAXChildrenAttribute, $0) as? [AXUIElement] ?? [] }
            if first(in: windows, identifiers: expandedIdentifiers, identifier: identifier, children: children) != nil { return true }
            guard let button = first(in: windows, identifiers: moduleIdentifiers, identifier: identifier, children: children) else { return false }
            guard AXUIElementPerformAction(button, kAXPressAction as CFString) == .success else {
                throw CommandFailure(message: "macOS didn’t open Screen Mirroring.")
            }
            return true
        }
    }

    /// Exact identifiers and a bounded walk: no destination row is ever selected automatically.
    static func first<Node>(in roots: [Node], identifiers: Set<String>, identifier: (Node) -> String?,
                            children: (Node) -> [Node], limit: Int = 400) -> Node? {
        var queue = roots
        var index = 0
        while index < queue.count, index < limit {
            let node = queue[index]
            index += 1
            if let id = identifier(node), identifiers.contains(id) { return node }
            queue.append(contentsOf: children(node).prefix(max(0, limit - queue.count)))
        }
        return nil
    }
}
