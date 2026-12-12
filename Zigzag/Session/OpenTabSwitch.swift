import AppKit

/// Fork: a link from another app whose page is already open in a tab brings that tab forward instead of opening it
/// again (specs/fork-links-from-other-apps.md).
@MainActor
enum OpenTabSwitch {
    /// The tab showing `url`, as the command bar's Switch to Tab matches it (`TabManager.normalize`), in any space
    /// or profile, open pins and favorites included; or the tab a link from another app opened with `url`, while it's
    /// still on that site. Windows are tried in the order given, each with its tab in front first, then its space's
    /// tabs in sidebar order, then its other spaces'. Private windows are never looked in. `index` is the window's
    /// place in `managers`.
    static func find(_ url: URL, in managers: [TabManager]) -> (tab: Tab, index: Int)? {
        let key = TabManager.normalize(url)
        for (index, manager) in managers.enumerated() where !manager.isPrivate && !manager.isInvalidated {
            let candidates = [manager.selectedTab].compactMap { $0 } + manager.navigableTabs + manager.allTabs
            if let tab = candidates.first(where: { shows(key, $0) }) { return (tab, index) }
        }
        return nil
    }

    private static func shows(_ key: String, _ tab: Tab) -> Bool {
        guard !tab.isClosed, let now = tab.url else { return false }
        if TabManager.normalize(now) == key { return true }
        guard let arrival = arrivals[tab.id] else { return false }
        return arrival.key == key && arrival.site == site(of: now)
    }

    /// The address a link from another app opened each tab with, and its site: a page can change its address as it
    /// loads (JupyterLab's `/lab?token=…` becomes `/lab/workspaces/auto-X`), and the same link should still find it.
    /// Kept until Zigzag quits.
    private static var arrivals: [UUID: (key: String, site: String)] = [:]

    /// Host and port, as `normalize` sees the host; the scheme doesn't count.
    private static func site(of url: URL) -> String {
        "\(url.host()?.lowercased().withoutWWW ?? ""):\(url.port.map(String.init) ?? "")"
    }

    /// Just after a link from another app opened: the tabs among `tabs` showing it remember it. Tabs no longer among
    /// them are forgotten.
    static func noteArrival(_ url: URL, among tabs: [Tab]) {
        let live = Set(tabs.filter { !$0.isClosed }.map(\.id))
        arrivals = arrivals.filter { live.contains($0.key) }
        let key = TabManager.normalize(url)
        for tab in tabs where live.contains(tab.id) && tab.url.map(TabManager.normalize) == key {
            arrivals[tab.id] = (key, site(of: url))
        }
    }

    /// Brings `window` forward on `tab`, in the tab's space, as switching to it there yourself would.
    static func show(_ tab: Tab, in window: BrowserWindowController) {
        let manager = window.tabManager
        // A favorite opens in the space you're in; anything else is seen in its own space.
        if !tab.isFavorite, tab.spaceID != manager.currentSpaceID { manager.switchToSpace(tab.spaceID) }
        manager.select(tab)
        if window.window?.isMiniaturized == true { window.window?.deminiaturize(nil) }
        window.window?.makeKeyAndOrderFront(nil)
        // Zigzag Mini would have come forward on its own, so the caller doesn't always activate the app.
        NSApp.activate()
    }
}

extension WindowManager {
    /// A link from another app: when its page is open in a tab of a normal window, that window comes forward on it,
    /// the window you used most recently first. Returns whether one did.
    func switchToOpenTab(for url: URL) -> Bool {
        var rest = controllers.filter { !$0.tabManager.isPrivate }
        var ordered: [BrowserWindowController] = []
        while let next = mostRecentlyFocused(rest) {
            ordered.append(next)
            rest.removeAll { $0 === next }
        }
        guard let found = OpenTabSwitch.find(url, in: ordered.map(\.tabManager)) else { return false }
        OpenTabSwitch.show(found.tab, in: ordered[found.index])
        return true
    }

    /// After a link from another app opened, in a tab or Zigzag Mini: the tab remembers the address it came with.
    func noteArrival(_ url: URL) {
        OpenTabSwitch.noteArrival(url, among: openTabs + MiniWindowController.all.map(\.tab))
    }
}
