import AppKit
import Testing
@testable import Zigzag

/// A link from another app whose page is already open in a tab brings that tab forward (specs/fork-links-from-other-apps.md).
@MainActor @Suite(.serialized)
struct ForkLinksFromOtherAppsTests {
    private var space: UUID { Library.shared.spaces[0].id }
    /// Addresses of this run alone, so no other test's tab can match.
    private let run = UUID().uuidString.prefix(8).lowercased()

    private func address(_ path: String) -> URL { URL(string: "http://127.0.0.1:9/fork-links/\(run)/\(path)")! }

    /// A manager with a tab at each address in `space`, without a window, the first selected.
    private func manager(_ urls: [URL?], in spaceID: UUID? = nil, isPrivate: Bool = false) -> (TabManager, [Tab]) {
        let spaceID = spaceID ?? space
        let manager = TabManager(spaceID: spaceID, isPrivate: isPrivate)
        let tabs = urls.map { Tab(url: $0, spaceID: spaceID) }
        manager.adopt(tabs, in: spaceID)
        if let first = tabs.first { manager.select(first) }
        return (manager, tabs)
    }

    /// A browser window known to `WindowManager`, behind the others, on `url` and then `front`, which is selected.
    /// Settings › Zigzag Mini's switch as `mini` says.
    private func inWindow(_ url: URL, front: URL, mini: Bool = false,
                          _ body: (BrowserWindowController, Tab, Tab) async throws -> Void) async throws {
        let before = Library.shared.snapshot
        let wasMini = MiniWindowController.opensExternalLinks
        MiniWindowController.opensExternalLinks = mini
        let window = WindowManager.shared.newWindow(url: url, spaceID: space, showCommandBar: false, placement: .behind)
        defer {
            window.window?.close()
            MiniWindowController.opensExternalLinks = wasMini
            Library.shared.restore(before)
        }
        let open = try #require(window.tabManager.selectedTab)
        let other = window.tabManager.newTab(url: front)
        #expect(window.tabManager.selectedTab === other)
        try await body(window, open, other)
    }

    // MARK: Switching

    @Test func aLinkAlreadyOpenComesForwardOnItsTab() async throws {
        try await inWindow(address("open"), front: address("front")) { window, open, _ in
            let count = WindowManager.shared.openTabs.count
            WindowManager.shared.openExternal(address("open"))
            #expect(window.tabManager.selectedTab === open)
            #expect(WindowManager.shared.openTabs.count == count)
        }
    }

    @Test func aPageHandedOffComesForwardOnItsTab() async throws {
        try await inWindow(address("handed"), front: address("front")) { window, open, _ in
            let count = WindowManager.shared.openTabs.count
            WindowManager.shared.openHandedOff(address("handed"))
            #expect(window.tabManager.selectedTab === open)
            #expect(WindowManager.shared.openTabs.count == count)
        }
    }

    @Test func theOpenTabWinsOverZigzagMini() async throws {
        try await inWindow(address("mini"), front: address("front"), mini: true) { window, open, _ in
            #expect(WindowManager.shared.opensInMini(address("mini")))
            let minis = MiniWindowController.all.count
            WindowManager.shared.openExternal(address("mini"))
            #expect(window.tabManager.selectedTab === open)
            #expect(MiniWindowController.all.count == minis)
        }
    }

    @Test func aTabInAnotherSpaceComesForwardInItsSpace() async throws {
        try await inWindow(address("here"), front: address("front")) { window, _, _ in
            let other = Library.shared.addSpace(name: "Fork links elsewhere").id
            let away = window.tabManager.newTab(url: address("away"), spaceID: other, select: false)
            #expect(window.tabManager.currentSpaceID == space)
            WindowManager.shared.openExternal(address("away"))
            #expect(window.tabManager.currentSpaceID == other)
            #expect(window.tabManager.selectedTab === away)
        }
    }

    @Test func aMinimizedWindowComesBack() async throws {
        try await inWindow(address("minimized"), front: address("front")) { window, open, _ in
            window.window?.miniaturize(nil)
            WindowManager.shared.openExternal(address("minimized"))
            #expect(window.window?.isMiniaturized == false)
            #expect(window.tabManager.selectedTab === open)
        }
    }

    @Test func aPageThatChangedItsAddressComesForward() async throws {
        try await inWindow(address("first"), front: address("front")) { _, _, _ in
            let link = address("lab?token=0123abcd")
            WindowManager.shared.openExternal(link)
            let opened = try #require(WindowManager.shared.openTabs.first { $0.url == link })
            defer { WindowManager.shared.window(of: opened)?.tabManager.close(opened) }
            opened.debugShow(address("lab/workspaces/auto-X"))
            let manager = try #require(WindowManager.shared.window(of: opened)?.tabManager)
            manager.select(try #require(manager.allTabs.first { $0 !== opened }))
            let count = WindowManager.shared.openTabs.count
            WindowManager.shared.openExternal(link)
            #expect(manager.selectedTab === opened)
            #expect(WindowManager.shared.openTabs.count == count)
        }
    }

    @Test func aLinkNotOpenOpensAsBefore() async throws {
        try await inWindow(address("open"), front: address("front")) { _, _, _ in
            #expect(!WindowManager.shared.switchToOpenTab(for: address("never")))
            #expect(!WindowManager.shared.switchToOpenTab(for: address("open/more")))
        }
    }

    @Test func linksFromInsideZigzagStillOpenATab() async throws {
        try await inWindow(address("inside"), front: address("front")) { _, open, _ in
            // Upstream already selects the page in the window the link goes to, so that is another window here.
            let target = WindowManager.shared.newWindow(url: address("target"), spaceID: space, showCommandBar: false, placement: .behind)
            let wasTarget = WindowManager.shared.debugTarget
            WindowManager.shared.debugTarget = target
            defer {
                WindowManager.shared.debugTarget = wasTarget
                target.window?.close()
            }
            let key = TabManager.normalize(address("inside"))
            let showing = { WindowManager.shared.openTabs.filter { $0.url.map(TabManager.normalize) == key } }
            #expect(showing().count == 1)
            WindowManager.shared.openFromZigzag(address("inside"))
            let both = showing()
            #expect(both.count == 2)
            #expect(both.contains { $0 !== open && WindowManager.shared.window(of: $0) === target })
        }
    }

    // MARK: Which tab

    @Test func theSameAddressIgnoresFragmentSchemeWWWAndSlash() {
        let (tabs, open) = manager([URL(string: "https://www.example.test/a/b/?q=1")!])
        defer { tabs.invalidate() }
        for same in ["http://example.test/a/b?q=1#part", "https://EXAMPLE.test/a/b//?q=1", "https://www.example.test/a/b?q=1"] {
            #expect(OpenTabSwitch.find(URL(string: same)!, in: [tabs])?.tab === open[0], "\(same)")
        }
        for other in ["https://example.test/a/b?q=2", "https://example.test/a/b", "https://example.test/a", "https://example.test/a/b/c?q=1",
                      "https://other.example.test/a/b?q=1"] {
            #expect(OpenTabSwitch.find(URL(string: other)!, in: [tabs]) == nil, "\(other)")
        }
    }

    @Test func theAddressALinkOpenedWithFindsItsTabOnItsSite() {
        let link = URL(string: "http://localhost:44455/lab?token=0123abcd")!
        let (tabs, open) = manager([link])
        defer { tabs.invalidate() }
        OpenTabSwitch.noteArrival(link, among: open)
        open[0].debugShow(URL(string: "http://localhost:44455/lab/workspaces/auto-X")!)
        #expect(OpenTabSwitch.find(link, in: [tabs])?.tab === open[0])
        // Another link to the site is another page.
        #expect(OpenTabSwitch.find(URL(string: "http://localhost:44455/lab?token=other")!, in: [tabs]) == nil)
        // Gone to another port or host: no longer that page.
        for elsewhere in ["http://localhost:8888/lab", "https://example.test/lab?token=0123abcd"] {
            open[0].debugShow(URL(string: elsewhere)!)
            #expect(OpenTabSwitch.find(link, in: [tabs]) == nil, "\(elsewhere)")
        }
        // A tab no link from another app opened has nothing to remember.
        let (other, plain) = manager([URL(string: "http://localhost:44455/lab/workspaces/auto-Y")!])
        defer { other.invalidate() }
        #expect(OpenTabSwitch.find(link, in: [other]) == nil)
        #expect(plain.count == 1)
    }

    @Test func theFrontWindowAndItsSpaceComeFirst() {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let other = Library.shared.addSpace(name: "Fork links order").id
        let url = address("page")
        // Elsewhere in another space, then below in this one, then in front.
        let (front, tabs) = manager([address("first"), url, url])
        defer { front.invalidate() }
        let away = front.newTab(url: url, spaceID: other, select: false)
        front.select(tabs[2])
        #expect(OpenTabSwitch.find(url, in: [front])?.tab === tabs[2])
        front.select(tabs[0])
        #expect(OpenTabSwitch.find(url, in: [front])?.tab === tabs[1])
        front.close(tabs[1])
        front.close(tabs[2])
        #expect(OpenTabSwitch.find(url, in: [front])?.tab === away)
        // A window listed before it wins.
        let (back, behind) = manager([url])
        defer { back.invalidate() }
        #expect(OpenTabSwitch.find(url, in: [back, front])?.tab === behind[0])
        #expect(OpenTabSwitch.find(url, in: [front, back])?.index == 0)
    }

    @Test func privateWindowsAreNeverSearched() {
        let url = address("private")
        let (secret, _) = manager([url], isPrivate: true)
        defer { secret.invalidate() }
        #expect(OpenTabSwitch.find(url, in: [secret]) == nil)
        let (everyday, tabs) = manager([url])
        defer { everyday.invalidate() }
        let found = OpenTabSwitch.find(url, in: [secret, everyday])
        #expect(found?.tab === tabs[0])
        #expect(found?.index == 1)
    }

    @Test func everyProfileAndOpenPinIsSearched() throws {
        let before = Library.shared.snapshot
        let info = Library.shared.addProfile(name: "Fork links profile")
        defer {
            _ = Library.shared.removeProfile(info.id)
            Library.shared.finishedRemovingProfile(info.id)
            Library.shared.restore(before)
        }
        let elsewhere = Library.shared.addSpace(name: "Fork links profile", profile: info.id).id
        let (tabs, _) = manager([address("home")])
        defer { tabs.invalidate() }
        let theirs = tabs.newTab(url: address("theirs"), spaceID: elsewhere, select: false)
        #expect(OpenTabSwitch.find(address("theirs"), in: [tabs])?.tab === theirs)
        let mark = try #require(Library.shared.addBookmark(url: address("pinned"), title: "Pinned", to: space))
        #expect(OpenTabSwitch.find(address("pinned"), in: [tabs]) == nil)
        tabs.openBookmark(mark)
        let pin = try #require(tabs.bookmarkTab(for: mark.id))
        #expect(OpenTabSwitch.find(address("pinned"), in: [tabs])?.tab === pin)
    }
}
