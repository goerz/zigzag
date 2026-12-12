import AppKit
import Testing
@testable import Zigzag

/// Settings › Appearance › Bars in the page’s color (fork): on, the bars above the page take its color as the top of
/// its card; off, they're on the window's frame and the card starts under them.
@MainActor
struct ForkBarColorTests {
    let window = NSRect(x: 0, y: 0, width: 1280, height: 800)
    let inset = Tokens.Metric.cardInset

    /// Runs `body` with these settings for this process only (the arguments domain, never saved), then as they were.
    private func with(_ settings: [String: Any], _ body: () throws -> Void) rethrows {
        let defaults = UserDefaults.standard
        let before = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        defaults.setVolatileDomain(before.merging(settings) { $1 }, forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(before, forName: UserDefaults.argumentDomain) }
        try body()
    }

    /// A window's root with the address in the bar above the page, and the bookmarks bar under it if asked.
    private func root(bookmarks: Bool = false) -> BrowserRootView {
        let sidebar = SidebarView()
        let root = BrowserRootView(sidebar: sidebar)
        root.frame = window
        sidebar.holdsAddress = false
        root.topBar.hold(buttons: sidebar.addressButtons, address: sidebar.address)
        root.barHoldsAddress = true
        root.showsTopBar = true
        root.showsBookmarksBar = bookmarks
        root.layoutSubtreeIfNeeded()
        return root
    }

    @Test func onTheBarsTakeThePagesColorAsBefore() {
        let suite = "ForkBarColorTests-\(UUID().uuidString)"
        let scratch = UserDefaults(suiteName: suite)!
        defer { scratch.removeScratchSuite(suite) }
        #expect(ForkBarColor.isOn(in: scratch), "on by default")
        scratch.set(false, forKey: ForkBarColor.key)
        #expect(!ForkBarColor.isOn(in: scratch))
        for borderless in [true, false] {
            with(["borderlessPage": borderless, ForkBarColor.key: true]) {
                let root = root(bookmarks: true)
                let page = root.cardFrame
                root.paintTopBar(.black)
                root.layoutSubtreeIfNeeded()
                #expect(root.topBarFrame.minY == (borderless ? 0 : inset))
                #expect(root.topBar.pageColor == .black && root.bookmarksBar.ground == .black)
                #expect(root.card.frame.minY == root.topBar.frame.minY && root.card.band == page.minY - root.topBar.frame.minY)
                // Framed, Settings' bar is the card's top in the card's own color.
                root.paintTopBar(nil)
                root.layoutSubtreeIfNeeded()
                #expect((root.card.band > 0) == !borderless)
            }
        }
    }

    @Test func offTheBarsAreOnTheFrameAndTheCardStartsUnderThem() {
        with(["borderlessPage": true, ForkBarColor.key: false]) {
            let root = root(bookmarks: true)
            root.paintTopBar(.black)
            root.layoutSubtreeIfNeeded()
            #expect(root.topBar.pageColor == nil && root.topBar.appearance == nil, "the frame's icons and text")
            #expect(root.bookmarksBar.ground == nil)
            #expect(root.card.band == 0 && root.card.frame == root.cardFrame)
            #expect(root.card.frame.minY == root.bookmarksBar.frame.maxY)
            #expect(root.glassFrame.contains(root.topBar.frame))

            // Without the bookmarks bar, the card starts right under the address bar.
            root.showsBookmarksBar = false
            root.layoutSubtreeIfNeeded()
            #expect(root.card.band == 0 && root.card.frame.minY == root.topBar.frame.maxY)

            // A bar there for a page's tools alone, with the address in the sidebar, keeps upstream's look.
            root.barHoldsAddress = false
            root.layoutSubtreeIfNeeded()
            #expect(root.topBar.pageColor == .black && root.card.band > 0)
        }
    }

    @Test func offFramedTheBarsStartAtTheWindowsTopAndTheCardKeepsItsMargins() {
        with(["borderlessPage": false, ForkBarColor.key: false]) {
            let root = root()
            root.paintTopBar(.black)
            root.layoutSubtreeIfNeeded()
            let page = root.card.frame
            #expect(root.topBarFrame.minY == 0 && root.topBar.frame.minY == 0)
            #expect(root.card.band == 0 && page.minY == root.topBar.frame.maxY)
            #expect(page.minX == root.sidebarWidth && page.maxX == window.maxX - inset && page.maxY == window.maxY - inset)

            // Settings, a PDF or Reader: the same card, unjoined.
            root.paintTopBar(nil)
            root.layoutSubtreeIfNeeded()
            #expect(root.topBar.pageColor == nil && root.card.band == 0 && root.card.frame == page)

            // The sidebar hidden: the bar is the window's width, the card a margin in on three sides, and the
            // lights where they'd be borderless.
            root.setSidebarVisible(false, animated: false)
            root.layoutSubtreeIfNeeded()
            let hidden = root.card.frame
            #expect(root.topBarFrame.minX == 0 && root.topBarFrame.width == window.width && root.topBarFrame.minY == 0)
            #expect(hidden.minX == inset && hidden.maxX == window.maxX - inset && hidden.maxY == window.maxY - inset)
            #expect(hidden.minY == root.topBar.frame.maxY && !root.barLightsFramed)

            // With the bookmarks bar, the card starts under it.
            root.showsBookmarksBar = true
            root.layoutSubtreeIfNeeded()
            #expect(root.bookmarksBar.ground == nil && root.card.frame.minY == root.bookmarksBar.frame.maxY)
        }
    }

    @Test func theRowIsUnderBookmarksBarWhileTheAddressBarIsAbove() {
        let title = String(localized: "Bars in the page’s color", comment: "A setting in Settings › Appearance (fork), under Bookmarks bar: the address bar and the bookmarks bar take the page's background color.")
        let bookmarks = String(localized: "Bookmarks bar", comment: "A setting in Settings › Appearance: the row of bookmarks over the page.")
        for place in AddressBarPlace.allCases {
            with(["addressBarPlace": place.rawValue]) {
                let settings = SettingsView(pane: .appearance)
                settings.debugFind("bookmarks bar")
                let found = settings.debugFound
                if place == .off {
                    #expect(!found.contains(title))
                } else {
                    let index = found.firstIndex(of: bookmarks)
                    #expect(index != nil && found.firstIndex(of: title) == index.map { $0 + 1 })
                }
            }
        }
        // It comes and goes as the address bar moves, with Settings open.
        let row = ForkBarColorSettings.row {}
        with(["addressBarPlace": AddressBarPlace.off.rawValue]) {
            NotificationCenter.default.post(name: BrowserRootView.addressPlaceChanged, object: nil)
            #expect(!row.isAvailable)
        }
        with(["addressBarPlace": AddressBarPlace.autohide.rawValue]) {
            NotificationCenter.default.post(name: BrowserRootView.addressPlaceChanged, object: nil)
            #expect(row.isAvailable)
        }
    }

    @Test func turnedOnOrOffEveryWindowChangesAtOnce() {
        let defaults = UserDefaults.standard
        let saved = defaults.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?[ForkBarColor.key]
        defer {
            if let saved { defaults.set(saved, forKey: ForkBarColor.key) } else { defaults.removeObject(forKey: ForkBarColor.key) }
        }
        with(["borderlessPage": false]) {
            defaults.set(true, forKey: ForkBarColor.key)
            let windows = [root(), root(bookmarks: true)]
            for root in windows { root.paintTopBar(.black) }
            for root in windows { root.layoutSubtreeIfNeeded() }
            let joined = windows.map(\.cardFrame)
            #expect(windows.allSatisfy { $0.card.band > 0 && $0.topBarFrame.minY == inset })

            // No layout asked for here: the setting's own change lays out every window.
            ForkBarColor.isOn = false
            #expect(windows.allSatisfy { $0.card.band == 0 && $0.topBar.pageColor == nil && $0.topBarFrame.minY == 0 })
            #expect(windows[1].bookmarksBar.ground == nil)

            ForkBarColor.isOn = true
            #expect(windows.allSatisfy { $0.card.band > 0 && $0.topBar.pageColor == .black })
            // The cards then travel back to where they were; the page area is there at once.
            #expect(windows.map(\.cardFrame) == joined)
        }
    }
}
