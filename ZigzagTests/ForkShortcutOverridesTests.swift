import AppKit
import Testing
import WebKit
@testable import Zigzag

/// A file of rules hands chosen keys to sites, as pressed or as another key (specs/fork-shortcut-overrides.md).
@MainActor @Suite(.serialized)
struct ForkShortcutOverridesTests {
    // MARK: Helpers

    private func rules(_ text: String) throws -> [ShortcutOverrideRule] {
        try ShortcutOverridesFile.parse(text).get()
    }

    private func error(_ text: String) -> ShortcutOverridesError? {
        if case .failure(let error) = ShortcutOverridesFile.parse(text) { return error }
        return nil
    }

    private func key(_ text: String) throws -> OverrideKey { try OverrideKey.parse(text).get() }

    /// A key event as the keyboard makes it for `text` (`cmd-shift-]`), for `window`.
    private func event(_ text: String, _ type: NSEvent.EventType = .keyDown, window: NSWindow? = nil) throws -> NSEvent {
        let parts = try key(text).eventParts
        return try #require(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: parts.modifierFlags, timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: window?.windowNumber ?? 0, context: nil, characters: parts.characters,
                                             charactersIgnoringModifiers: parts.charactersIgnoringModifiers, isARepeat: false, keyCode: parts.keyCode))
    }

    /// A store of its own, on defaults of its own, with the file at `path` (none for nil).
    private func store(path: String?) -> (ShortcutOverrides, UserDefaults) {
        let suite = "fork-shortcut-overrides-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        if let path { defaults.set(path, forKey: ShortcutOverrides.pathKey) }
        return (ShortcutOverrides(defaults: defaults), defaults)
    }

    private func waitFor(_ condition: () -> Bool, seconds: Double = 5) async throws {
        for _ in 0..<Int(seconds * 50) where !condition() { try await Task.sleep(for: .milliseconds(20)) }
    }

    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("fork-shortcut-overrides-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Two sites: a made-up app recognized by its meta tag, and one by an address.
    private static let file = """
    # Made-up rules.
    [[site]]
    name = "Notebook"
    match = 'meta[name="made-up-notebook"]'
    keys = { "cmd-shift-]" = "ctrl-shift-]", "cmd-w" = "cmd-w" }

    [[site]]
    name = "Local"
    match = "body"
    url = ["http://localhost:*", "http://127.0.0.1:*"]

    [site.keys]
    "cmd-shift-[" = "cmd-shift-["
    "cmd-shift-\\\\" = "cmd-shift-\\\\"
    "cmd-alt-up" = "cmd-alt-up"
    """

    // MARK: The file

    @Test func anEmptyPathMeansNoRules() async throws {
        let (store, _) = store(path: nil)
        #expect(store.path.isEmpty)
        #expect(store.status == .off)
        #expect(store.rules.isEmpty)
        #expect(ShortcutOverridesSettings.detail(for: .off).contains("Empty for none"))
        // A file set, then the path emptied: no rules again.
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("rules.toml")
        try Self.file.write(to: file, atomically: true, encoding: .utf8)
        store.path = file.path
        try await waitFor { store.rules.count == 2 }
        #expect(store.rules.count == 2)
        store.path = "  "
        #expect(store.status == .off)
        #expect(store.rules.isEmpty)
    }

    @Test func aChangedFileIsReadAgain() async throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("rules.toml")
        // Created after the path is set.
        let (store, _) = store(path: file.path)
        #expect(store.status == .missing)
        try Self.file.write(to: file, atomically: false, encoding: .utf8)
        try await waitFor { store.status == .ready(sites: 2) }
        #expect(store.status == .ready(sites: 2))
        // Replaced, as editors save: a new file moved over the old one.
        let one = dir.appendingPathComponent("new.toml")
        try "[[site]]\nname = \"One\"\nmatch = \"body\"\nkeys = { }\n".write(to: one, atomically: false, encoding: .utf8)
        _ = try FileManager.default.replaceItemAt(file, withItemAt: one)
        try await waitFor { store.status == .ready(sites: 1) }
        #expect(store.rules.map(\.name) == ["One"])
        // Changed in place, and again after the replace (the watch follows the new file).
        try Self.file.write(to: file, atomically: false, encoding: .utf8)
        try await waitFor { store.status == .ready(sites: 2) }
        #expect(store.rules.map(\.name) == ["Notebook", "Local"])
        // A ~ path is read from home.
        #expect(store.fileURL?.path == file.standardizedFileURL.path)
        let (home, _) = self.store(path: "~/made-up-overrides-\(UUID().uuidString).toml")
        #expect(home.fileURL?.path.hasPrefix(FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path) == true)
    }

    @Test func readsSiteTablesInOrder() throws {
        let read = try rules(Self.file)
        #expect(read.map(\.name) == ["Notebook", "Local"])
        #expect(read[0].match == #"meta[name="made-up-notebook"]"#)
        #expect(read[0].url == nil)
        #expect(read[0].keys == [try key("cmd-shift-]"): try key("ctrl-shift-]"), try key("cmd-w"): try key("cmd-w")])
        // url as a list; keys as a table of its own.
        #expect(read[1].url == ["http://localhost:*", "http://127.0.0.1:*"])
        #expect(Set(read[1].keys.keys) == [try key("cmd-shift-["), try key("cmd-shift-\\"), try key("cmd-alt-up")])
        // url as one pattern.
        let one = try rules("[[site]]\nname = \"A\"\nmatch = \"body\"\nurl = \"http://localhost:*\"\nkeys = { }\n")
        #expect(one[0].url == ["http://localhost:*"])
        // No sites at all: no rules, and no error.
        #expect(try rules("# nothing yet\n").isEmpty)
    }

    @Test func keyNamesParse() throws {
        let cases: [(String, String, UInt16)] = [
            ("cmd-shift-]", "cmd-shift-]", 30), ("shift-cmd-]", "cmd-shift-]", 30), ("ctrl-shift-[", "ctrl-shift-[", 33),
            ("cmd-,", "cmd-,", 43), ("cmd-shift-\\", "cmd-shift-\\", 42), ("cmd--", "cmd--", 27), ("cmd-shift--", "cmd-shift--", 27),
            ("-", "-", 27), ("opt-a", "alt-a", 0), ("alt-1", "alt-1", 18), ("cmd-alt-up", "cmd-alt-up", 126),
            ("ctrl-shift-left", "ctrl-shift-left", 123), ("right", "right", 124), ("down", "down", 125), ("tab", "tab", 48),
            ("space", "space", 49), ("return", "return", 36), ("escape", "escape", 53), ("delete", "delete", 51),
            ("f1", "f1", 122), ("ctrl-f12", "ctrl-f12", 111), ("cmd-`", "cmd-`", 50), ("cmd-'", "cmd-'", 39),
        ]
        for (text, written, code) in cases {
            let parsed = try key(text)
            #expect(parsed.description == written, "\(text)")
            #expect(parsed.keyCode == code, "\(text)")
        }
        // Shift is a modifier, never another character; names are the US key caps'.
        for bad in ["cmd-}", "cmd-A", "cmd-!", "hyper-a", "cmd-", "cmd--a", "cmd-pageup", "cmd-é", ""] {
            if case .success = OverrideKey.parse(bad) { Issue.record("\(bad) parsed") }
        }
        // A pressed ⇧⌘] is the key named cmd-shift-], though its characters are "}".
        let pressed = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command, .shift], timestamp: 0, windowNumber: 0,
                                                    context: nil, characters: "}", charactersIgnoringModifiers: "}", isARepeat: false, keyCode: 30))
        #expect(try key("cmd-shift-]").matches(pressed))
        #expect(!(try key("cmd-]").matches(pressed)))
        #expect(!(try key("ctrl-shift-]").matches(pressed)))
        // Caps Lock and the function key's flag don't count as modifiers.
        let arrow = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.control, .shift, .function, .numericPad, .capsLock],
                                                  timestamp: 0, windowNumber: 0, context: nil, characters: "\u{F702}",
                                                  charactersIgnoringModifiers: "\u{F702}", isARepeat: false, keyCode: 123))
        #expect(try key("ctrl-shift-left").matches(arrow))
    }

    @Test func aBadFileUsesNoRulesAndSaysWhy() async throws {
        // Not TOML.
        let syntax = error("[[site]]\nname = \"A\"\nmatch = body\n")
        #expect(syntax?.line == 3)
        // A field missing: the line of its [[site]].
        let missing = error("[[site]]\nname = \"A\"\nmatch = \"body\"\nkeys = { }\n\n[[site]]\nname = \"B\"\nkeys = { }\n")
        #expect(missing?.line == 6)
        #expect(missing?.message.contains("match") == true)
        #expect(error("[[site]]\nmatch = \"body\"\nkeys = { }\n")?.message.contains("name") == true)
        #expect(error("[[site]]\nname = \"A\"\nmatch = \"body\"\n")?.message.contains("keys") == true)
        // A key Zigzag can't read: the line it's on.
        let badKey = error("[[site]]\nname = \"A\"\nmatch = \"body\"\n[site.keys]\n\"cmd-shift-]\" = \"cmd-shift-]\"\n\"cmd-}\" = \"cmd-}\"\n")
        #expect(badKey?.line == 6)
        // An empty url, or none in a list.
        #expect(error("[[site]]\nname = \"A\"\nmatch = \"body\"\nurl = \"\"\nkeys = { }\n")?.line == 4)
        #expect(error("[[site]]\nname = \"A\"\nmatch = \"body\"\nurl = []\nkeys = { }\n")?.message.contains("url") == true)
        // A key listed twice in one rule, however its modifiers are ordered: the line of the first it's found on.
        let twice = error("[[site]]\nname = \"A\"\nmatch = \"body\"\n[site.keys]\n\"cmd-shift-]\" = \"cmd-shift-]\"\n\"shift-cmd-]\" = \"ctrl-]\"\n")
        #expect(twice?.message.contains("twice") == true)
        #expect(twice?.line == 5 || twice?.line == 6)
        // A key named in a comment doesn't take the line from the key itself.
        let commented = error("[[site]]\nname = \"A\"\nmatch = \"body\"\n# cmd-} is not how to write it\n[site.keys]\n\"cmd-}\" = \"cmd-}\"\n")
        #expect(commented?.line == 6)
        // A value of the wrong kind.
        let wrong = error("[[site]]\nname = \"A\"\nmatch = \"body\"\nurl = 4\nkeys = { }\n")
        #expect(wrong?.line == 4)
        #expect(wrong?.text.hasPrefix("Line 4: ") == true)
        // A selector no page can read: found once the file is read, and then no rule from the file is used.
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("rules.toml")
        try (Self.file + "\n[[site]]\nname = \"Broken\"\nmatch = \"div[[\"\nkeys = { }\n").write(to: file, atomically: true, encoding: .utf8)
        let (store, _) = store(path: file.path)
        try await waitFor { if case .invalid = store.status { return true }; return false }
        guard case .invalid(let invalid) = store.status else { Issue.record("read as \(store.status)"); return }
        #expect(invalid.line == 18)
        #expect(store.rules.isEmpty)
        #expect(ShortcutOverridesSettings.detail(for: store.status).contains("Line 18: "))
        // Fixed: the rules are used again.
        try Self.file.write(to: file, atomically: true, encoding: .utf8)
        try await waitFor { store.status == .ready(sites: 2) }
        #expect(store.rules.count == 2)
    }

    @Test func commandQCantBeTaken() throws {
        let taken = error("[[site]]\nname = \"A\"\nmatch = \"body\"\n[site.keys]\n\"cmd-shift-]\" = \"cmd-shift-]\"\n\"cmd-q\" = \"cmd-q\"\n")
        #expect(taken?.line == 6)
        #expect(taken?.message.contains("⌘Q") == true)
        // Not as the key the page gets either.
        #expect(error("[[site]]\nname = \"A\"\nmatch = \"body\"\nkeys = { \"cmd-k\" = \"cmd-q\" }\n")?.message.contains("⌘Q") == true)
        // Other keys with Q are fine.
        #expect(try rules("[[site]]\nname = \"A\"\nmatch = \"body\"\nkeys = { \"cmd-shift-q\" = \"ctrl-q\" }\n").count == 1)
    }

    @Test func aMissingFileUsesNoRules() throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (missing, _) = store(path: dir.appendingPathComponent("none.toml").path)
        #expect(missing.status == .missing)
        #expect(missing.rules.isEmpty)
        #expect(ShortcutOverridesSettings.detail(for: .missing).contains("not found"))
        // A folder where the file should be can't be read.
        let (folder, _) = store(path: dir.path)
        guard case .unreadable = folder.status else { Issue.record("read as \(folder.status)"); return }
        #expect(folder.rules.isEmpty)
    }

    // MARK: Which pages

    @Test func theFirstRuleThatFitsWins() throws {
        let read = try rules(Self.file)
        // Both selectors found something on a local page: the first in the file wins.
        #expect(ShortcutOverrideRule.first(of: read, address: "http://localhost:8888/lab", found: [true, true])?.name == "Notebook")
        #expect(ShortcutOverrideRule.first(of: read, address: "http://localhost:8888/lab", found: [false, true])?.name == "Local")
        // The second's address doesn't fit: none.
        #expect(ShortcutOverrideRule.first(of: read, address: "https://example.com/", found: [false, true]) == nil)
        #expect(ShortcutOverrideRule.first(of: read, address: "https://example.com/", found: [true, true])?.name == "Notebook")
        #expect(ShortcutOverrideRule.first(of: read, address: "http://localhost:1/", found: [false, false]) == nil)
    }

    @Test func urlPatternsMatchTheWholeAddress() throws {
        #expect(ShortcutOverrideRule.fits("http://localhost:8888/lab/tree/a.ipynb", pattern: "http://localhost:*"))
        #expect(!ShortcutOverrideRule.fits("https://localhost:8888/", pattern: "http://localhost:*"))
        // The whole address: a pattern found inside it isn't enough.
        #expect(!ShortcutOverrideRule.fits("http://evil.example/?http://localhost:1", pattern: "http://localhost:*"))
        #expect(!ShortcutOverrideRule.fits("http://localhost:1/x", pattern: "http://localhost:1"))
        #expect(ShortcutOverrideRule.fits("http://localhost:1", pattern: "http://localhost:1"))
        #expect(ShortcutOverrideRule.fits("https://a.example/x/b", pattern: "https://*.example/*/b"))
        #expect(!ShortcutOverrideRule.fits("https://a.example/x/bc", pattern: "https://*.example/*/b"))
        #expect(ShortcutOverrideRule.fits("ab", pattern: "a*b"))
        #expect(!ShortcutOverrideRule.fits("ab", pattern: "a*b*b"))
        // A list: any one fitting is enough.
        let local = try #require(try rules(Self.file).last)
        #expect(local.fits(address: "http://127.0.0.1:8888/lab", found: true))
        #expect(local.fits(address: "http://localhost:8888/lab", found: true))
        #expect(!local.fits(address: "http://example.com/", found: true))
        #expect(!local.fits(address: "http://localhost:8888/lab", found: false))
    }

    /// A browser window with a page that logs its keys (`zzLog`) selected, and a second tab beside it.
    private func onPage(_ html: String, _ body: (BrowserWindowController, WKWebView, LocalPageServer, URL) async throws -> Void) async throws {
        let logger = """
        <script>window.zzLog = []; for (const type of ['keydown', 'keyup']) addEventListener(type, (e) => {
          zzLog.push([type, e.code, ['meta', 'ctrl', 'alt', 'shift'].filter((m) => e[m + 'Key']).join('+'), e.key].join(' ')) }, true)</script>
        """
        let server = try LocalPageServer { _, path in
            path.hasPrefix("/plain") ? .html("<title>Plain</title>\(logger)<p>plain") : .html(html.replacingOccurrences(of: "LOGGER", with: logger))
        }
        let base = try await server.start()
        defer { server.stop() }
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let page = base.appendingPathComponent("app")
        let tab = Tab(url: page, title: "App", spaceID: space)
        manager.adopt([tab, Tab(url: base.appendingPathComponent("plain"), title: "Other", spaceID: space)], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 900, height: 600))
        defer { controller.window?.close() }
        (controller.window as? BrowserWindow)?.debugActsKey = true
        let webView = try #require(tab.webView)
        try await waitFor { webView.url == page && !webView.isLoading }
        controller.window?.makeFirstResponder(webView)
        try await body(controller, webView, server, base)
    }

    private func log(_ webView: WKWebView) async throws -> [String] {
        try await webView.evaluateJavaScript("zzLog.splice(0)") as? [String] ?? []
    }

    private func keysLogged(_ webView: WKWebView, count: Int) async throws -> [String] {
        var logged: [String] = []
        for _ in 0..<100 where logged.count < count {
            logged += try await log(webView)
            if logged.count < count { try await Task.sleep(for: .milliseconds(20)) }
        }
        return logged
    }

    /// A logged key without its `key`: its type, code and modifiers.
    private static func withoutKey(_ line: String) -> String { line.split(separator: " ").prefix(3).joined(separator: " ") }

    private static let appPage = #"<title>App</title><meta name="made-up-notebook">LOGGER<textarea id="t">alpha beta</textarea>"#

    @Test func aNewDocumentIsCheckedAgain() async throws {
        let read = try rules(Self.file)
        ShortcutOverrides.shared.debugUse(read)
        defer { ShortcutOverrides.shared.debugUse(nil) }
        try await onPage(Self.appPage) { _, webView, _, base in
            let overrides = ShortcutOverrides.shared
            try await waitFor { overrides.rule(for: webView)?.name == "Notebook" }
            #expect(overrides.rule(for: webView)?.name == "Notebook")
            // The same document at another address keeps its rule.
            _ = try await webView.evaluateJavaScript("history.pushState({}, '', '/app/notebook-2'); location.hash = 'x'; 1")
            try await Task.sleep(for: .milliseconds(300))
            #expect(overrides.rule(for: webView)?.name == "Notebook")
            // A new document: no rule until it's checked, then the one that fits it (the address rule here).
            webView.load(URLRequest(url: base.appendingPathComponent("plain")))
            try await waitFor { webView.url?.path == "/plain" && !webView.isLoading && overrides.rule(for: webView)?.name != "Notebook" }
            try await waitFor { overrides.rule(for: webView) != nil }
            #expect(overrides.rule(for: webView)?.name == "Local")
            // The file's rules change: open pages follow them.
            overrides.debugUse([read[0]])
            try await waitFor { overrides.rule(for: webView) == nil }
            #expect(overrides.rule(for: webView) == nil)
        }
    }

    // MARK: The keys

    private static let identity = """
    [[site]]
    name = "Notebook"
    match = 'meta[name="made-up-notebook"]'
    keys = { "cmd-shift-]" = "cmd-shift-]", "cmd-w" = "cmd-w", "cmd-t" = "cmd-t", "ctrl-shift-left" = "ctrl-shift-left", "ctrl-j" = "ctrl-j" }
    """

    @Test func aKeyMappedToItselfIsOnlyThePages() async throws {
        let rule = try #require(try rules(Self.identity).first)
        try await onPage(Self.appPage) { controller, webView, _, _ in
            ShortcutOverrides.shared.debugSetRule(rule, for: webView)
            defer { ShortcutOverrides.shared.debugSetRule(nil, for: webView) }
            let window = controller.window
            let tabs = controller.tabManager.allTabs.count, selected = controller.tabManager.selectedTab
            for text in ["cmd-shift-]", "cmd-w", "cmd-t"] {
                let down = try event(text, window: window)
                #expect(ShortcutOverrides.handle(down))
                // The page leaves it, so WebKit sends it back to the app: stopped there, never handed over again.
                #expect(ShortcutOverrides.handle(down))
            }
            // Once each. The key ⌘ gives is WebKit's to work out; the key and modifiers are what's checked.
            let logged = try await keysLogged(webView, count: 3)
            try await Task.sleep(for: .milliseconds(200))
            #expect((logged + (try await log(webView))).map(Self.withoutKey) == ["keydown BracketRight meta+shift", "keydown KeyW meta", "keydown KeyT meta"])
            try await Task.sleep(for: .milliseconds(300))
            #expect(controller.tabManager.allTabs.count == tabs)
            #expect(controller.tabManager.selectedTab === selected)
            // WebKit still does what the key does in a field the page leaves alone: ⌃⇧← selects to the line's start.
            _ = try await webView.evaluateJavaScript("const t = document.getElementById('t'); t.focus(); t.setSelectionRange(10, 10); 1")
            #expect(ShortcutOverrides.handle(try event("ctrl-shift-left", window: window)))
            var selection: [Int]?
            for _ in 0..<50 where selection != [0, 10] {
                try await Task.sleep(for: .milliseconds(20))
                selection = try await webView.evaluateJavaScript("[t.selectionStart, t.selectionEnd]") as? [Int]
            }
            #expect(selection == [0, 10])
        }
    }

    @Test func aMappedKeyReachesThePageAsTheOther() async throws {
        let rule = try #require(try rules(Self.file).first)
        try await onPage(Self.appPage) { controller, webView, _, _ in
            ShortcutOverrides.shared.debugSetRule(rule, for: webView)
            defer { ShortcutOverrides.shared.debugSetRule(nil, for: webView) }
            let selected = controller.tabManager.selectedTab
            #expect(ShortcutOverrides.handle(try event("cmd-shift-]", window: controller.window)))
            #expect(ShortcutOverrides.handle(try event("cmd-shift-]", .keyUp, window: controller.window)))
            let logged = try await keysLogged(webView, count: 2)
            #expect(logged == ["keydown BracketRight ctrl+shift }", "keyup BracketRight ctrl+shift }"])
            try await Task.sleep(for: .milliseconds(300))
            #expect(controller.tabManager.selectedTab === selected)
            // Let go in another app (⌘Tab before ] came up): the next press of ] gives the page the key up it missed,
            // and a plain ], which isn't remapped, keeps its own key up.
            #expect(ShortcutOverrides.handle(try event("cmd-shift-]", window: controller.window)))
            #expect(try await keysLogged(webView, count: 1) == ["keydown BracketRight ctrl+shift }"])
            #expect(!ShortcutOverrides.handle(try event("]", window: controller.window)))
            #expect(try await keysLogged(webView, count: 1) == ["keyup BracketRight ctrl+shift }"])
            #expect(!ShortcutOverrides.handle(try event("]", .keyUp, window: controller.window)))
            // Held, a key repeats without a key up between.
            let repeated = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command, .shift], timestamp: ProcessInfo.processInfo.systemUptime,
                                                         windowNumber: controller.window?.windowNumber ?? 0, context: nil, characters: "}",
                                                         charactersIgnoringModifiers: "}", isARepeat: true, keyCode: 30))
            #expect(ShortcutOverrides.handle(try event("cmd-shift-]", window: controller.window)))
            #expect(ShortcutOverrides.handle(repeated))
            #expect(ShortcutOverrides.handle(try event("cmd-shift-]", .keyUp, window: controller.window)))
            #expect(try await keysLogged(webView, count: 3) == ["keydown BracketRight ctrl+shift }", "keydown BracketRight ctrl+shift }",
                                                                "keyup BracketRight ctrl+shift }"])
        }
        // What the other key carries: a US keyboard's characters, code and flags.
        let other = try key("ctrl-shift-]").eventParts
        #expect(other.keyCode == 30)
        #expect(other.charactersIgnoringModifiers == "}")
        #expect(other.modifierFlags.intersection([.command, .control, .option, .shift]) == [.control, .shift])
        #expect(try key("alt-a").eventParts.characters == "å")
        #expect(try key("f5").eventParts.modifierFlags.contains(.function))
        #expect(try key("ctrl-left").eventParts.charactersIgnoringModifiers == String(UnicodeScalar(NSLeftArrowFunctionKey)!))
    }

    @Test func aKeyZigzagDoesntUseIsMappedToo() async throws {
        let rule = try #require(try rules("[[site]]\nname = \"N\"\nmatch = 'meta[name=\"made-up-notebook\"]'\nkeys = { \"cmd-k\" = \"ctrl-k\" }\n").first)
        try await onPage(Self.appPage) { controller, webView, _, _ in
            ShortcutOverrides.shared.debugSetRule(rule, for: webView)
            defer { ShortcutOverrides.shared.debugSetRule(nil, for: webView) }
            #expect(ShortcutOverrides.handle(try event("cmd-k", window: controller.window)))
            #expect(ShortcutOverrides.handle(try event("cmd-k", .keyUp, window: controller.window)))
            let logged = try await keysLogged(webView, count: 2)
            #expect(logged == ["keydown KeyK ctrl k", "keyup KeyK ctrl k"])
        }
    }

    @Test func theRuleWinsOverEveryOtherUseOfTheKey() async throws {
        let rule = try #require(try rules(Self.identity).first)
        let vim = VimKeys.isOn
        VimKeys.isOn = true
        defer { VimKeys.isOn = vim }
        try await onPage(Self.appPage) { controller, webView, _, _ in
            ShortcutOverrides.shared.debugSetRule(rule, for: webView)
            defer { ShortcutOverrides.shared.debugSetRule(nil, for: webView) }
            let window = try #require(controller.window)
            let selected = controller.tabManager.selectedTab
            // ⌃J is Vim's next tab, ⇧⌘] the menu's (one of the keys the browser keeps): both through the app's own way in.
            let vimKey = try event("ctrl-j", window: window)
            #expect(VimKeys.move(for: vimKey) == .nextTab)
            NSApp.sendEvent(vimKey)
            NSApp.sendEvent(try event("cmd-shift-]", window: window))
            let logged = try await keysLogged(webView, count: 2)
            #expect(logged.map(Self.withoutKey) == ["keydown KeyJ ctrl", "keydown BracketRight meta+shift"])
            try await Task.sleep(for: .milliseconds(300))
            #expect(controller.tabManager.selectedTab === selected)
            // Without the rule, the same keys are the browser's.
            ShortcutOverrides.shared.debugSetRule(nil, for: webView)
            #expect(!ShortcutOverrides.handle(try event("ctrl-j", window: window)))
            #expect(!ShortcutOverrides.handle(try event("cmd-shift-]", window: window)))
        }
    }

    @Test func zigzagsOwnFieldsKeepTheirKeys() async throws {
        let rule = try #require(try rules(Self.identity).first)
        try await onPage(Self.appPage) { controller, webView, _, _ in
            ShortcutOverrides.shared.debugSetRule(rule, for: webView)
            defer { ShortcutOverrides.shared.debugSetRule(nil, for: webView) }
            let window = try #require(controller.window)
            #expect(ShortcutOverrides.pageWithKeys(for: try event("cmd-shift-]", window: window)) === webView)
            // A field of Zigzag's own (as the command bar's, find's or a rename's) has the keyboard.
            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 100, height: 20))
            window.contentView?.addSubview(field)
            defer { field.removeFromSuperview() }
            #expect(window.makeFirstResponder(field))
            #expect(!ShortcutOverrides.handle(try event("cmd-shift-]", window: window)))
            #expect(!ShortcutOverrides.handle(try event("cmd-w", window: window)))
            // The window itself (the sidebar's rows answer through it).
            window.makeFirstResponder(nil)
            #expect(!ShortcutOverrides.handle(try event("cmd-shift-]", window: window)))
            #expect(try await log(webView).isEmpty)
        }
    }

    @Test func otherKeysAndPagesAreUnchanged() async throws {
        let rule = try #require(try rules(Self.identity).first)
        try await onPage(Self.appPage) { controller, webView, _, _ in
            let window = try #require(controller.window)
            // A page no rule fits.
            ShortcutOverrides.shared.debugSetRule(nil, for: webView)
            #expect(!ShortcutOverrides.handle(try event("cmd-shift-]", window: window)))
            // A key the rule doesn't list.
            ShortcutOverrides.shared.debugSetRule(rule, for: webView)
            defer { ShortcutOverrides.shared.debugSetRule(nil, for: webView) }
            for text in ["cmd-l", "cmd-shift-[", "cmd-alt-shift-]", "ctrl-shift-]", "a"] {
                #expect(!ShortcutOverrides.handle(try event(text, window: window)), "\(text)")
            }
            // A key up nothing was remapped for.
            #expect(!ShortcutOverrides.handle(try event("cmd-shift-]", .keyUp, window: window)))
            #expect(try await log(webView).isEmpty)
        }
    }
}
