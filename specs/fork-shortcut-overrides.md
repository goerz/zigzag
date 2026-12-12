# Shortcut overrides (fork)

Some sites are full applications with keyboard shortcuts of their own (JupyterLab, Pluto, SpaceStation). A file of rules hands chosen keys to such a site, so the browser steps aside: ⇧⌘] switches notebooks in Jupyter instead of switching tabs.

## The file
- Settings › Shortcuts › Shortcut Overrides → the path of a TOML file, typed or chosen with Choose…; empty, as it starts, means no overrides.
  Test: ForkShortcutOverridesTests.anEmptyPathMeansNoRules
- A path set, Zigzag launched, or the file changed, replaced, or created on disk → the rules are read again; no restart, and tabs already open follow the new rules.
  Test: ForkShortcutOverridesTests.aChangedFileIsReadAgain
- The file is `[[site]]` tables, each with `name`, `match` (a CSS selector), `keys` (a table of key → key), and an optional `url`: a pattern with `*` for any run of characters, or a list of them.
  Test: ForkShortcutOverridesTests.readsSiteTablesInOrder
- A key is written as modifiers and a key joined by `-`, like `cmd-shift-]`: modifiers `cmd`, `ctrl`, `alt` (or `opt`), `shift`, in any order; the key as its key cap types it without Shift (`]`, `a`, `1`), or by name (`left`, `right`, `up`, `down`, `tab`, `space`, `return`, `escape`, `delete`, `f1`–`f12`).
  Test: ForkShortcutOverridesTests.keyNamesParse
- A file that doesn't parse, a rule missing `name`, `match` or `keys`, a selector that isn't valid, an empty `url`, a key Zigzag can't read, or a key listed twice in one rule → Settings shows the error with its line under the path, and no rule from the file is used until it reads cleanly.
  Test: ForkShortcutOverridesTests.aBadFileUsesNoRulesAndSaysWhy
- ⌘Q in a rule's keys → the same error; ⌘Q always quits.
  Test: ForkShortcutOverridesTests.commandQCantBeTaken
- The path missing or the file unreadable → Settings says so; no rules.
  Test: ForkShortcutOverridesTests.aMissingFileUsesNoRules

## Which pages
- A page whose top document has an element that `match` finds once its HTML is parsed, and whose address fits `url` when the rule has one → the tab follows that rule. The first rule in the file that fits wins.
  Test: ForkShortcutOverridesTests.theFirstRuleThatFitsWins
- `url` → matched against the whole address, `*` standing for any run of characters (`http://localhost:*`); with a list, any one pattern fitting is enough.
  Test: ForkShortcutOverridesTests.urlPatternsMatchTheWholeAddress
- The page moves to another address without loading a new document (JupyterLab opening a notebook) → the tab keeps its rule; a new document loaded in the tab → checked again, and until then no rule.
  Test: ForkShortcutOverridesTests.aNewDocumentIsCheckedAgain
- The same rules in a browser window, a private window, Zigzag Mini, and an installed app's window.
  No test yet.

## The keys
- A key a rule maps to itself, pressed with the page focused → the page gets it, even one the browser otherwise keeps (⇧⌘], ⌘W, ⌘T); nothing in Zigzag runs, also when the page doesn't use it.
  Test: ForkShortcutOverridesTests.aKeyMappedToItselfIsOnlyThePages
- A key a rule maps to another, pressed with the page focused → the page gets the other key (its `key`, `code` and modifiers as a US keyboard makes them), down and up; nothing in Zigzag runs for either key.
  Test: ForkShortcutOverridesTests.aMappedKeyReachesThePageAsTheOther
- A key Zigzag has no use for, mapped to another (`cmd-k` → `ctrl-k`) → the same: the page gets the other key, so the rule gives the site a shortcut of its own.
  Test: ForkShortcutOverridesTests.aKeyZigzagDoesntUseIsMappedToo
- A key in the rule → it wins over Settings › Shortcuts, Vim keys, and the keys the browser keeps.
  Test: ForkShortcutOverridesTests.theRuleWinsOverEveryOtherUseOfTheKey
- Focus in Zigzag's own fields or views (the command bar, the find bar, a rename, the sidebar) → the key is the browser's as usual.
  Test: ForkShortcutOverridesTests.zigzagsOwnFieldsKeepTheirKeys
- A key the rule doesn't list, or a page no rule fits → as without overrides.
  Test: ForkShortcutOverridesTests.otherKeysAndPagesAreUnchanged
