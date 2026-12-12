import AppKit
import WebKit

/// Shortcut overrides (fork, `specs/fork-shortcut-overrides.md`): a TOML file of rules, each handing chosen keys to
/// the pages its CSS selector finds something in, as pressed or as another key. A page is checked once its HTML is
/// parsed, so the key path answers from what's known; the file is read again whenever it changes on disk.
@MainActor
final class ShortcutOverrides: NSObject {
    static let shared: ShortcutOverrides = {
        let shared = ShortcutOverrides()
        #if DEBUG
        shared.listenForDebugCommands()
        #endif
        return shared
    }()

    /// Where Settings › Shortcuts › Shortcut Overrides keeps the file's path. Not `ShortcutOverrides`: Shortcuts.swift
    /// keeps changed menu shortcuts under that.
    static let pathKey = "ForkShortcutOverridesFile"
    static let messageName = "zigzagShortcutOverrides"

    /// What Settings says under the path.
    enum Status: Equatable {
        case off
        case reading
        case missing
        case unreadable(String)
        case invalid(ShortcutOverridesError)
        case ready(sites: Int)
    }

    /// Settings' text field and the rules read, or a path set, change it.
    let changed = Signal<Void>()

    private(set) var status: Status = .off
    private(set) var rules: [ShortcutOverrideRule] = []
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        super.init()
        reload()
    }

    // MARK: The file

    /// As typed or chosen; empty means no overrides.
    var path: String {
        get { defaults.string(forKey: Self.pathKey) ?? "" }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed != path else { return }
            if trimmed.isEmpty { defaults.removeObject(forKey: Self.pathKey) } else { defaults.set(trimmed, forKey: Self.pathKey) }
            reload()
        }
    }

    /// The path with `~` expanded, or nil when it's empty.
    var fileURL: URL? {
        path.isEmpty ? nil : URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL
    }

    private var generation = 0

    /// Reads the file again: on launch, a new path, or a change on disk. A file that doesn't read cleanly gives no rules.
    func reload() {
        generation += 1
        let current = generation
        watch()
        guard let url = fileURL else { return settle(.off, rules: []) }
        guard FileManager.default.fileExists(atPath: url.path) else { return settle(.missing, rules: []) }
        let text: String
        do { text = try String(contentsOf: url, encoding: .utf8) } catch { return settle(.unreadable(error.localizedDescription), rules: []) }
        switch ShortcutOverridesFile.parse(text) {
        case .failure(let error): settle(.invalid(error), rules: [])
        case .success(let parsed):
            // Kept as it was while the selectors are checked, unless nothing was read yet.
            if case .ready = status {} else { status = .reading; changed.send() }
            Task { [weak self] in
                let bad = await SelectorCheck.firstInvalid(in: parsed)
                guard let self, current == self.generation else { return }
                if let bad {
                    self.settle(.invalid(ShortcutOverridesError("“\(bad.match)” in “\(bad.name)” isn’t a CSS selector.", line: bad.matchLine)), rules: [])
                } else {
                    self.settle(.ready(sites: parsed.count), rules: parsed)
                }
            }
        }
    }

    private func settle(_ status: Status, rules: [ShortcutOverrideRule]) {
        let rulesChanged = rules != self.rules
        self.status = status
        self.rules = rules
        if rulesChanged { checkAllPages() }
        changed.send()
    }

    // Watching: the file itself, and its folder, since editors save by writing a new file and moving it over the old.
    private var sources: [DispatchSourceFileSystemObject] = []
    private let reloadSoon = Debouncer(delay: 0.15)

    private func watch() {
        sources.forEach { $0.cancel() }
        sources = []
        guard let url = fileURL else { return }
        for (target, events) in [(url, DispatchSource.FileSystemEvent([.write, .extend, .delete, .rename, .attrib])),
                                 (url.deletingLastPathComponent(), DispatchSource.FileSystemEvent.write)] {
            let descriptor = open(target.path, O_EVTONLY)
            guard descriptor >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: events, queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated { self?.reloadSoon.call { self?.reload() } }
            }
            source.setCancelHandler { close(descriptor) }
            source.resume()
            sources.append(source)
        }
    }

    // MARK: Which page follows which rule

    private final class Page {
        var rule: ShortcutOverrideRule?
        /// Counts the documents the page has had, so a check that answers after the next one began is dropped.
        var document = 0
    }

    private let pages = NSMapTable<WKWebView, Page>.weakToStrongObjects()

    /// The rule a page follows, if any.
    func rule(for webView: WKWebView) -> ShortcutOverrideRule? { pages.object(forKey: webView)?.rule }

    /// Every page's web view: its script says when a new document starts, when its HTML is parsed, and when it's
    /// left or comes back from the back-forward cache. `WebKitSetup.configure` calls it with the other page scripts.
    static func attach(to controller: WKUserContentController) {
        controller.addUserScript(script)
        controller.add(Messages.shared, contentWorld: .defaultClient, name: messageName)
    }

    static let script = WKUserScript(source: """
    (() => {
      const post = (what) => { try { webkit.messageHandlers.\(messageName).postMessage(what) } catch (e) {} };
      post('start');
      addEventListener('pagehide', () => post('leave'));
      addEventListener('pageshow', (event) => { if (event.persisted) post('parsed') });
      if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', () => post('parsed'), { once: true });
      else post('parsed');
    })();
    """, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient)

    private final class Messages: NSObject, WKScriptMessageHandler {
        static let shared = Messages()
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, let webView = message.webView, let what = message.body as? String else { return }
            ShortcutOverrides.shared.pageSaid(what, in: webView)
        }
    }

    func pageSaid(_ what: String, in webView: WKWebView) {
        let page = pages.object(forKey: webView) ?? { let page = Page(); pages.setObject(page, forKey: webView); return page }()
        switch what {
        case "start", "leave":
            // A new document, or the page going away: no rule until the next one is checked.
            page.document += 1
            page.rule = nil
        case "parsed": check(webView, page: page)
        default: break
        }
    }

    /// Runs each rule's selector in the page's top document, in Zigzag's own world, and keeps the first rule that fits.
    private func check(_ webView: WKWebView, page: Page) {
        let rules = rules
        let document = page.document
        guard !rules.isEmpty else { page.rule = nil; return }
        let body = """
        if (document.readyState === 'loading') return null;
        return { address: location.href, found: selectors.map((s) => { try { return document.querySelector(s) !== null } catch (e) { return false } }) };
        """
        webView.callAsyncJavaScript(body, arguments: ["selectors": rules.map(\.match)], in: nil, in: .defaultClient) { [weak self, weak page] result in
            guard let self, let page, page.document == document, rules == self.rules else { return }
            guard case .success(let value) = result, let answer = value as? [String: Any], let address = answer["address"] as? String,
                  let found = answer["found"] as? [Bool] else { return }
            page.rule = ShortcutOverrideRule.first(of: rules, address: address, found: found)
        }
    }

    /// The rules changed: every open page is checked again.
    private func checkAllPages() {
        for webView in pages.keyEnumerator().allObjects.compactMap({ $0 as? WKWebView }) {
            guard let page = pages.object(forKey: webView) else { continue }
            page.rule = nil
            check(webView, page: page)
        }
    }

    #if DEBUG
    /// Debug builds: "app.zigzag.debug.overrides" takes `state <path>` (the status and each page's rule, as JSON),
    /// `path <file>` (as Settings sets it), `focus` (the keyboard in the front page) and `post <key> [down|up]` (`cmd-shift-]`: its key down and up, or one of them into the app's queue, as typed keys arrive). Kept apart from
    /// `DebugBridge`, which is upstream's.
    func listenForDebugCommands() {
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(debugCommand(_:)), name: .init("app.zigzag.debug.overrides"),
                                                            object: nil, suspensionBehavior: .deliverImmediately)
    }

    @objc private nonisolated func debugCommand(_ note: Notification) {
        let command = note.object as? String ?? ""
        DispatchQueue.main.async { MainActor.assumeIsolated { self.runDebugCommand(command) } }
    }

    private func runDebugCommand(_ command: String) {
        let parts = command.split(separator: " ", maxSplits: 1).map(String.init)
        let arg = parts.count > 1 ? parts[1] : ""
        switch parts.first ?? "" {
        case "state":
            let rows = pages.keyEnumerator().allObjects.compactMap { $0 as? WKWebView }.map { webView in
                ["url": webView.url?.absoluteString ?? "", "rule": pages.object(forKey: webView)?.rule?.name ?? ""]
            }
            let responder = NSApp.keyWindow?.firstResponder.map { String(describing: type(of: $0)) } ?? "none"
            let state: [String: Any] = ["status": String(describing: status), "rules": rules.map(\.name), "pages": rows, "responder": responder,
                                        "detail": ShortcutOverridesSettings.detail(for: status)]
            if let data = try? JSONSerialization.data(withJSONObject: state, options: [.prettyPrinted, .sortedKeys]) {
                try? data.write(to: URL(fileURLWithPath: arg))
            }
        case "path": path = arg
        case "focus":
            // The keyboard in the front window's page, as a click in it would put it.
            if let controller = WindowManager.shared.controllers.first(where: { $0.window?.isKeyWindow == true }) ?? WindowManager.shared.controllers.first,
               let webView = controller.selectedWebView {
                controller.window?.makeFirstResponder(webView)
            }
        case "post":
            // post <key> [down|up]: one half alone, as a key let go in another app.
            let words = arg.split(separator: " ").map(String.init)
            guard let name = words.first, case .success(let key) = OverrideKey.parse(name), let window = NSApp.keyWindow ?? NSApp.mainWindow else { return }
            let parts = key.eventParts
            let types: [NSEvent.EventType] = words.contains("down") ? [.keyDown] : words.contains("up") ? [.keyUp] : [.keyDown, .keyUp]
            for type in types {
                if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: parts.modifierFlags, timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: window.windowNumber, context: nil, characters: parts.characters,
                                                charactersIgnoringModifiers: parts.charactersIgnoringModifiers, isARepeat: false, keyCode: parts.keyCode) {
                    NSApp.postEvent(event, atStart: false)
                }
            }
        default: break
        }
    }

    /// Tests: these rules, as if read from a file, and every page checked again. Nil reads the file again.
    func debugUse(_ rules: [ShortcutOverrideRule]?) {
        guard let rules else { return reload() }
        generation += 1
        settle(.ready(sites: rules.count), rules: rules)
    }

    /// Tests: a page that follows this rule, as if checked.
    func debugSetRule(_ rule: ShortcutOverrideRule?, for webView: WKWebView) {
        let page = pages.object(forKey: webView) ?? { let page = Page(); pages.setObject(page, forKey: webView); return page }()
        page.rule = rule
    }
    #endif

    // MARK: The keys

    private struct Sent {
        let type: NSEvent.EventType
        let timestamp: TimeInterval
        let keyCode: UInt16
        let at: Date
    }

    /// Events handed to pages, which come back from WebKit to the app when the page doesn't take them.
    private var sent: [Sent] = []
    /// Remapped keys held down: the pressed key's code → the key the page got, whose key up follows the pressed one's.
    private var held: [UInt16: Held] = [:]

    private struct Held {
        let key: OverrideKey
        weak var webView: WKWebView?
    }

    /// Called first from `ZigzagApplication.sendEvent`: true when the key went to a page by a rule, or is one of those
    /// coming back, and must go no further.
    static func handle(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown || event.type == .keyUp else { return false }
        return shared.handle(event)
    }

    private func handle(_ event: NSEvent) -> Bool {
        if isSent(event) { return true }
        if event.type == .keyUp, let pressed = held.removeValue(forKey: event.keyCode) {
            if let webView = pressed.webView { deliver(pressed.key, type: .keyUp, like: event, to: webView) }
            return true
        }
        // A new press of a key held for a remap: the last one was let go where Zigzag didn't hear it (in another app
        // after ⌘Tab). Its page gets the key up it missed, and the old press no longer takes this key's next key up.
        if event.type == .keyDown, !event.isARepeat, let stale = held.removeValue(forKey: event.keyCode), let webView = stale.webView {
            deliver(stale.key, type: .keyUp, like: event, to: webView)
        }
        guard event.type == .keyDown, let webView = Self.pageWithKeys(for: event), let rule = rule(for: webView),
              let target = rule.target(for: event) else { return false }
        if target.matches(event) {
            remember(event)
            webView.keyDown(with: event)
        } else {
            held[event.keyCode] = Held(key: target, webView: webView)
            deliver(target, type: .keyDown, like: event, to: webView)
        }
        return true
    }

    /// The web view with the keyboard in the key window, if a page has it rather than one of Zigzag's own views.
    static func pageWithKeys(for event: NSEvent) -> WKWebView? {
        guard let window = event.window ?? NSApp.window(withWindowNumber: event.windowNumber), window.isKeyWindow,
              var view = window.firstResponder as? NSView else { return nil }
        while !(view is WKWebView) {
            guard let parent = view.superview else { return nil }
            view = parent
        }
        return view as? WKWebView
    }

    /// Sends `key` to the page as a key down or up made like `event`, for its window, with a time of its own.
    private func deliver(_ key: OverrideKey, type: NSEvent.EventType, like event: NSEvent, to webView: WKWebView) {
        let parts = key.eventParts
        let time = ProcessInfo.processInfo.systemUptime + Double.random(in: 0.000_001...0.000_999)
        guard let made = NSEvent.keyEvent(with: type, location: event.locationInWindow, modifierFlags: parts.modifierFlags, timestamp: time,
                                          windowNumber: webView.window?.windowNumber ?? event.windowNumber, context: nil,
                                          characters: parts.characters, charactersIgnoringModifiers: parts.charactersIgnoringModifiers,
                                          isARepeat: type == .keyDown && event.isARepeat, keyCode: parts.keyCode) else { return }
        remember(made)
        if type == .keyDown { webView.keyDown(with: made) } else { webView.keyUp(with: made) }
    }

    private func remember(_ event: NSEvent) {
        let now = Date()
        sent.removeAll { now.timeIntervalSince($0.at) > 30 }
        sent.append(Sent(type: event.type, timestamp: event.timestamp, keyCode: event.keyCode, at: now))
    }

    private func isSent(_ event: NSEvent) -> Bool {
        !sent.isEmpty && sent.contains { $0.type == event.type && $0.timestamp == event.timestamp && $0.keyCode == event.keyCode }
    }
}

/// Whether each rule's `match` is a CSS selector, asked of an empty page of Zigzag's own.
@MainActor
enum SelectorCheck {
    private static var webView: WKWebView?

    static func firstInvalid(in rules: [ShortcutOverrideRule]) async -> ShortcutOverrideRule? {
        guard !rules.isEmpty else { return nil }
        let webView = webView ?? WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        Self.webView = webView
        let body = """
        const fragment = document.createDocumentFragment();
        return selectors.map((s) => { try { fragment.querySelector(s); return true } catch (e) { return false } });
        """
        let answer = try? await webView.callAsyncJavaScript(body, arguments: ["selectors": rules.map(\.match)], contentWorld: .defaultClient)
        guard let valid = answer as? [Bool], valid.count == rules.count else { return nil }
        return zip(rules, valid).first { !$0.1 }?.0
    }
}
