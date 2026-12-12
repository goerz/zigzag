# Shortcut overrides (fork)

**Status: built** (`Zigzag/Web/ShortcutOverrideRules.swift`, `Zigzag/Web/ShortcutOverrides.swift`, `Zigzag/Settings/ShortcutOverridesSettings.swift`). Behavior is in `specs/fork-shortcut-overrides.md`. This is the plan as it was written; what was built differs in these ways:

- Detection needs no hook in `Tab.swift`. A main-frame script in `.defaultClient` is added in `WebKitSetup.configure` beside `FramePacing`. It posts `start` at document start and on `pagehide`, which clears the rule. It posts `parsed` at DOMContentLoaded and when a page comes back from the back-forward cache. Zigzag then runs every selector in one `callAsyncJavaScript` call, and a document counter drops answers that arrive late.
- Selectors are checked when the file loads, in a hidden blank `WKWebView`. An invalid one makes the whole file invalid, with the line of its `match`.
- The Settings row is added in `reloadShortcuts`, where the pane's rows are rebuilt, not in `buildShortcuts`.
- A remapped key's characters come from macOS's own US layout (`UCKeyTranslate`), so ⌥a gives å and ⌃] the control character, as a real keyboard does. Named keys come from `MCPKeyPress`. `delete` is the key a Mac labels delete (Backspace).
- A remapped key's own key-up is swallowed, and the other key's key-up is sent in its place. A key mapped to itself passes its original event to the web view, and its key-up goes on as usual.
- `ShortcutOverrides.swift` has a Debug-only distributed-notification channel, `app.zigzag.debug.overrides`, with `state`, `path`, `focus`, and `post` commands for driving Zigzag Dev. It is kept apart from upstream's `DebugBridge`.

Goal: a TOML file of per-site rules that hands chosen keys to a page, either as typed (`cmd-shift-]` → `cmd-shift-]`) or as another key (`cmd-shift-]` → `ctrl-shift-]`). Sites are recognized by something in their HTML, optionally narrowed by address. The motivating cases are JupyterLab (⌃⇧] / ⌃⇧[ switch its tabs), Pluto, and SpaceStation (whose `frontend/common/HubShortcuts.js` already listens for ⇧⌘] / ⇧⌘[, which Zigzag never lets through today because Next Tab is in `BrowserWindow.browserActions`).

## Example file

```toml
# First rule that fits wins: SpaceStation carries Pluto's markers, so it comes first.

[[site]]
name = "SpaceStation"
match = 'meta[name="description"][content^="SpaceStation"]'
keys = { "cmd-shift-]" = "cmd-shift-]", "cmd-shift-[" = "cmd-shift-[" }

[[site]]
name = "Pluto"
match = 'meta[name="pluto-insertion-spot-meta"]'
keys = { }

[[site]]
name = "Jupyter"
match = "script#jupyter-config-data"
url = "http://localhost:*"
keys = { "cmd-shift-]" = "ctrl-shift-]", "cmd-shift-[" = "ctrl-shift-[" }
```

Markers, checked against the real HTML: `script#jupyter-config-data` is in every page template of `jupyterlab_server` and `notebook` (Lab, Notebook 7, tree, edit, terminals); `meta[name="pluto-insertion-spot-meta"]` is in Pluto's `index.html` and `editor.html` (and so in SpaceStation's, which derive from them). Both are in the server-rendered HTML, so they are there as soon as the document is parsed, before any app JavaScript runs.

## Pieces

All new code in new files; upstream files get one-line hooks.

### 1. Rules: `Zigzag/Web/ShortcutOverrides.swift` (new)

- `struct ShortcutOverrideRule { name, match, url: String?, keys: [KeyCombo: KeyCombo] }` and a parser from the TOML text, returning rules or an error with a line number. Pure and `nonisolated`, so the tests can feed it strings.
- Key names: parse `cmd-shift-]` into modifiers + a key. Watch the `-` key itself (`cmd--`, `cmd-shift--`): split on `-` but treat a trailing empty part as the minus key. Shift is a modifier, never a different character: `cmd-shift-]`, not `cmd-}`.
- Matching a pressed `NSEvent` to a rule's key: compare the four modifiers and the physical key (`keyCode`). Don't go by `Shortcuts.combo(from:)` (`Zigzag/Settings/Shortcuts.swift:313`): it reads `charactersIgnoringModifiers`, which keeps Shift's effect, so ⇧⌘] reads as `}`. The key names are US key caps, so a US keyCode table (the one `MCPKeyPress` has) maps names to codes.
- Building the event for a mapped key: `MCPKeyPress` (`Zigzag/MCP/MCPKeys.swift`) already turns a key name into `characters`, `charactersIgnoringModifiers` and a US `keyCode` for synthesized events. Reuse it (e.g. map our combo to its `key` and modifiers) rather than writing a second key table, adding to it only if a key is missing. The `keyCode` matters: WebKit derives the DOM `code` and legacy `keyCode` from it, and JupyterLab's Lumino keymap reads those.
- TOML: add a Codable TOML package to `project.yml` (`packages:`, pinned with `exactVersion` like the others), e.g. dduan's `TOMLDecoder`. Pick one that reports line numbers in errors and is Swift 6 clean. Use `[[site]]` arrays so order is defined.
- Validation: unknown key names, missing fields, `⌘Q` anywhere in `keys` → error. Selector validity can only be checked in a page; do it with the first check (see 2) and report it through the same error path, or check it once in a blank `WKWebView` when the file loads. Either is fine.

### 2. Which tab follows which rule

- A store object (`ShortcutOverrides.shared`) holds the rules, the path, the current error, and per web view the rule that fits (keyed weakly by `WKWebView`, or a property on the tab via a small extension). The key path has to answer synchronously, so the per-page answer is computed ahead of time.
- When to check: as soon as a new main-frame document is parsed (DOMContentLoaded), not at the `load` event, which JupyterLab reaches late. A `WKUserScript` at `.atDocumentEnd`, `forMainFrameOnly: true`, in `.defaultClient`, posting to a message handler, then the native side runs `document.querySelector` for each rule's selector with `evaluateJavaScript(in: .defaultClient)` and takes the first rule whose selector hits and whose `url` fits. Look at how `FramePacing.swift` and `Reader.swift` register their script plus handler on each tab's content controller and hook in at the same place (one line in `Tab.swift` near line 998, or wherever those are added).
- Clear the tab's rule when a new main-frame navigation commits (a new document), so a page you leave never keeps the old rule. `pushState` and hash changes don't commit a navigation, so JupyterLab keeps its rule.
- When the file changes: re-run the check in every open web view.
- Private windows, Zigzag Mini and installed-app windows all use web views made by the same code paths; confirm the hook covers them.

### 3. The keys

Hook: one line at the top of `ZigzagApplication.send(_:)` (`Zigzag/App/ZigzagApplication.swift`), next to `MCPKeyDelivery.stopsOnTheWayBack`. That's the earliest point, before the menu bar, Vim keys, ⌃Tab's switcher and `BrowserWindow.performKeyEquivalent`, and it sees every key, ⌘ or not. `ShortcutOverrides.handle(event) -> Bool`:

1. Our own events coming back: a key the page didn't take returns from WebKit to `NSApp.sendEvent` on its way to the menus (that's how `MCPKeyDelivery` catches press_key's). Recognize events we handed to a page (the same object, or same type, timestamp and keyCode, as `MCPKeyDelivery.isAgentEvent` does) and return true: they go no further. Check this first, or the re-sent event is treated as a new press and loops.
2. A keyDown in the key window whose first responder is inside a `WKWebView` (see `BrowserWindow.isInPage`, private; write a small equivalent, don't change upstream's access), and whose web view has a rule listing this key:
   - mapped to itself: hand the event to the web view (`webView.keyDown(with:)`), remember it, return true;
   - mapped to another: build the other key's keyDown (window number, timestamp a hair after now, as `MCPKeyDelivery.events` does), hand it to the web view, remember it, return true.
3. The matching keyUp: for a remapped key, send the other key's keyUp too and swallow the original's, so the page sees a matched pair. ⌘-held keys often don't deliver a keyUp on macOS at all; don't wait for one.
4. Everything else: return false, and the event goes on as today.

Focus in Zigzag's own fields means the first responder isn't in a web view, so those keep their keys with no extra code. Repeat events (`isARepeat`) should go through the same path.

If something turns out to reach `BrowserWindow.performKeyEquivalent` without passing `NSApp.sendEvent` (a key equivalent AppKit dispatches some other way), add a second one-line check at the top of that method rather than restructuring it.

### 4. Settings

In `buildShortcuts()` (`Zigzag/Settings/SettingsView.swift:2797`), one call to a builder in a new file (`Zigzag/Settings/ShortcutOverridesSettings.swift`) that adds a box "Shortcut Overrides": a path field, a Choose… button (an open panel for `.toml`), and a status line under them (the error with its line, "File not found", or "N sites" when it reads cleanly). Use the drawn controls from `Zigzag/Design` and the tokens, as the rest of the pane does; check light and dark. Strings through `String(localized:comment:)`, English only.

Store the path in `UserDefaults` under a key of the fork's own (not `ShortcutOverrides`: `Shortcuts.swift` already uses that key for changed menu shortcuts). Expand `~`.

Watch the file with a `DispatchSource` file-system object source on the file, and also on its folder, since editors save by writing a new file and renaming it over the old one (the file's descriptor then points at the deleted one). Re-open the watch after each change. Debounce a little.

## Tests

`ZigzagTests/ForkShortcutOverridesTests.swift`, one test per name in the spec. Most are pure: parsing, key names, URL patterns, first-match order, error lines, ⌘Q. For the key path, test `ShortcutOverrides.handle` with made-up events and a web view in a test window, as `PageShortcutsTests` and the MCP key tests do (look at how those check that a key reached the page, e.g. a `keydown` listener writing to a global). Only made-up pages and data.

`make test` doesn't run on this Mac at the moment (the test host quits at launch), so the tests have to be written and compile, but checking happens in the app (below). Run `make test ONLY="ForkShortcutOverridesTests SpecLinksTests"` once anyway; if it does run, good.

## Checking in Zigzag Dev

`make debug` builds and launches Zigzag Dev. Drive it with:

- the Debug bridge (`Zigzag/App/DebugBridge.swift`, Debug builds only), which has `key`, `keyprobe`, `js` and `state` commands among others. It takes commands as the object of a distributed notification named `app.zigzag.debug` (post one with a few lines of `xcrun swift -e`; there's no `zz` script in this repo), or at launch from `ZIGZAG_DEBUG_COMMANDS` (`make debug ARGS=...` or the environment). Read `key` and `keyprobe` before using them: `key` sends through the real event path, `keyprobe` can skip parts of it;
- or real keystrokes from System Events (`osascript`) with Zigzag Dev in front;
- or the zigzag MCP tools, if they reach Zigzag Dev rather than the installed app (check before relying on them; the installed app is the user's daily browser, leave it alone).

Pages to try:

- JupyterLab: `jupyter lab --no-browser --port 8899` (in the scratchpad, with two notebooks open). ⇧⌘] / ⇧⌘[ should move between the notebooks, and Zigzag's tabs must not change.
- Pluto: `julia -e 'using Pluto; Pluto.run(launch_browser=false)'`.
- SpaceStation: `~/Documents/Programming/SpaceStation.jl` (README has the run command). ⇧⌘] should switch its notebook tabs; this needs the identity mapping and the key reaching a notebook's iframe.
- A made-up local page with a `keydown` listener that logs `key`, `code`, `keyCode` and the modifiers, to check what a remapped key looks like to a page.
- Negative checks: a page no rule fits (⇧⌘] switches Zigzag tabs), the command bar open over a matching page (⇧⌘] is Zigzag's), a key not listed (⌘L still opens the address), a broken file (Settings shows the error; no rule applies), editing the file while Jupyter is open (takes effect without reload).

## Commit

One commit, `feat: hand chosen keys to sites in a shortcut overrides file`, with the spec file, the edited line in `specs/shortcuts.md`, this plan, the code, the tests, `project.yml` and the regenerated `Zigzag.xcodeproj`. Only when the user asks.
