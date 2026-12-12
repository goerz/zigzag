import AppKit
import Carbon.HIToolbox
import TOMLDecoder

/// A key with its modifiers, as a shortcut overrides file names it (`cmd-shift-]`): the four modifiers and a key on a
/// US keyboard, written as its key cap types it without Shift, or by name. Fork only (`specs/fork-shortcut-overrides.md`).
nonisolated struct OverrideKey: Hashable, Sendable, CustomStringConvertible {
    struct Modifiers: OptionSet, Hashable, Sendable {
        let rawValue: Int
        static let command = Modifiers(rawValue: 1)
        static let control = Modifiers(rawValue: 2)
        static let option = Modifiers(rawValue: 4)
        static let shift = Modifiers(rawValue: 8)
    }

    let modifiers: Modifiers
    /// The key cap's character (`]`, `a`, `1`) or its name (`left`, `f1`).
    let key: String
    /// The US keyboard's key code: the physical key, which a pressed key is matched by.
    let keyCode: UInt16

    /// "cmd-shift-]", modifiers in a fixed order.
    var description: String {
        let names: [(Modifiers, String)] = [(.command, "cmd"), (.control, "ctrl"), (.option, "alt"), (.shift, "shift")]
        return (names.filter { modifiers.contains($0.0) }.map(\.1) + [key]).joined(separator: "-")
    }

    var modifierFlags: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if modifiers.contains(.command) { flags.insert(.command) }
        if modifiers.contains(.control) { flags.insert(.control) }
        if modifiers.contains(.option) { flags.insert(.option) }
        if modifiers.contains(.shift) { flags.insert(.shift) }
        return flags
    }

    /// ⌘Q, which always quits.
    var isQuit: Bool { modifiers == .command && key == "q" }

    static let modifierNames: [String: Modifiers] = ["cmd": .command, "ctrl": .control, "alt": .option, "opt": .option, "shift": .shift]

    /// The keys with a character on their cap, unshifted, as a US keyboard has them.
    static let characterKeys = Set("abcdefghijklmnopqrstuvwxyz0123456789-=[]\\;',./`")

    /// The same keys' characters with Shift.
    static let shifted: [Character: Character] = Dictionary(uniqueKeysWithValues: zip("1234567890-=[]\\;',./`", "!@#$%^&*()_+{}|:\"<>?~"))

    /// Keys by name, with their key codes. `delete` is the key a Mac keyboard labels delete (Backspace).
    static let namedKeys: [String: UInt16] = {
        var keys: [String: UInt16] = ["left": 123, "right": 124, "up": 126, "down": 125, "tab": 48, "space": 49,
                                      "return": 36, "escape": 53, "delete": 51]
        let functionCodes: [UInt16] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111]
        for (index, code) in functionCodes.enumerated() { keys["f\(index + 1)"] = code }
        return keys
    }()

    init(modifiers: Modifiers, key: String, keyCode: UInt16) {
        self.modifiers = modifiers
        self.key = key
        self.keyCode = keyCode
    }

    /// Reads `cmd-shift-]`, `ctrl-left`, `cmd--` (the minus key), or a key alone. Nil with what's wrong.
    static func parse(_ text: String) -> Result<OverrideKey, ShortcutOverridesError> {
        func failure(_ message: String) -> Result<OverrideKey, ShortcutOverridesError> { .failure(ShortcutOverridesError(message)) }
        var keyPart: String
        var modifierParts: [String]
        if text == "-" {
            keyPart = "-"
            modifierParts = []
        } else if text.hasSuffix("--") {
            keyPart = "-"
            modifierParts = String(text.dropLast(2)).components(separatedBy: "-")
        } else {
            var parts = text.components(separatedBy: "-")
            keyPart = parts.removeLast()
            modifierParts = parts
        }
        var modifiers: Modifiers = []
        for part in modifierParts {
            guard let modifier = modifierNames[part.lowercased()] else {
                return failure(part.isEmpty ? "“\(text)” isn’t a key: write it like cmd-shift-]."
                               : "“\(part)” in “\(text)” isn’t a modifier: use cmd, ctrl, alt (or opt) and shift.")
            }
            modifiers.insert(modifier)
        }
        if keyPart.count == 1, let character = keyPart.first {
            if characterKeys.contains(character) {
                return .success(OverrideKey(modifiers: modifiers, key: keyPart, keyCode: (try? MCPKeyPress.parse(keyPart, modifiers: []).get())?.keyCode ?? 0))
            }
            if let plain = shifted.first(where: { $0.value == character })?.key ?? (character.isUppercase ? Character(character.lowercased()) : nil) {
                return failure("“\(text)”: write the key as its cap types it without Shift, with shift- before it, like shift-\(plain).")
            }
        }
        if let code = namedKeys[keyPart.lowercased()] {
            return .success(OverrideKey(modifiers: modifiers, key: keyPart.lowercased(), keyCode: code))
        }
        return failure("“\(keyPart)” in “\(text)” isn’t a key Zigzag knows: use a key cap’s character (], a, 1) or left, right, up, down, tab, space, return, escape, delete, f1 to f12.")
    }

    /// Whether this is the key pressed: the same physical key and the same four modifiers.
    func matches(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown || event.type == .keyUp else { return false }
        return event.keyCode == keyCode && Self.modifiers(of: event) == modifiers
    }

    static func modifiers(of event: NSEvent) -> Modifiers {
        let flags = event.modifierFlags
        var modifiers: Modifiers = []
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        return modifiers
    }

    /// What a key event for this key carries on a US keyboard: its characters with and without the modifiers, its
    /// flags and its key code. Named keys come from press_key's table (`MCPKeyPress`); a key cap's characters from
    /// the US layout itself, so ⌃] and ⌥a carry what macOS would make of them.
    struct EventParts: Equatable, Sendable {
        let characters: String
        let charactersIgnoringModifiers: String
        let modifierFlags: NSEvent.ModifierFlags
        let keyCode: UInt16
    }

    var eventParts: EventParts {
        if key.count > 1, key.hasPrefix("f"), let number = Int(key.dropFirst()) {
            let character = String(UnicodeScalar(UInt32(NSF1FunctionKey + number - 1)).map(Character.init) ?? " ")
            return EventParts(characters: character, charactersIgnoringModifiers: character, modifierFlags: modifierFlags.union(.function), keyCode: keyCode)
        }
        let mcpNames: [String: String] = ["left": "ArrowLeft", "right": "ArrowRight", "up": "ArrowUp", "down": "ArrowDown", "tab": "Tab",
                                          "space": "Space", "return": "Enter", "escape": "Escape", "delete": "Backspace"]
        var given: [String] = []
        if modifiers.contains(.shift) { given.append("shift") }
        if modifiers.contains(.option) { given.append("alt") }
        if modifiers.contains(.control) { given.append("ctrl") }
        if modifiers.contains(.command) { given.append("meta") }
        if let name = mcpNames[key], case .success(let press) = MCPKeyPress.parse(name, modifiers: given) {
            return EventParts(characters: press.characters, charactersIgnoringModifiers: press.charactersIgnoringModifiers,
                              modifierFlags: press.modifierFlags, keyCode: keyCode)
        }
        let character = key.first.map { modifiers.contains(.shift) ? (Self.shifted[$0] ?? Character($0.uppercased())) : $0 } ?? " "
        var characters = String(character), ignoring = String(character)
        if case .success(let press) = MCPKeyPress.parse(String(character), modifiers: given) {
            characters = press.characters
            ignoring = press.charactersIgnoringModifiers
        }
        // The US layout's own answer, where it gives one (⌥a is å, ⌃] is the group separator).
        if let typed = USLayout.characters(keyCode: keyCode, modifiers: modifiers), !typed.isEmpty { characters = typed }
        if let plain = USLayout.characters(keyCode: keyCode, modifiers: modifiers.intersection(.shift)), !plain.isEmpty { ignoring = plain }
        return EventParts(characters: characters, charactersIgnoringModifiers: ignoring, modifierFlags: modifierFlags, keyCode: keyCode)
    }
}

/// What a US keyboard types for a key code with modifiers, from macOS's own US layout. Nil where it isn't there.
nonisolated enum USLayout {
    static func characters(keyCode: UInt16, modifiers: OverrideKey.Modifiers) -> String? {
        guard let data = layoutData else { return nil }
        var carbon: UInt32 = 0
        if modifiers.contains(.shift) { carbon |= UInt32(shiftKey) }
        if modifiers.contains(.option) { carbon |= UInt32(optionKey) }
        if modifiers.contains(.control) { carbon |= UInt32(controlKey) }
        if modifiers.contains(.command) { carbon |= UInt32(cmdKey) }
        var deadKeys: UInt32 = 0
        var length = 0
        var chars = [UniChar](repeating: 0, count: 8)
        let status = data.withUnsafeBytes { raw -> OSStatus in
            guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return -1 }
            return UCKeyTranslate(layout, keyCode, UInt16(kUCKeyActionDown), (carbon >> 8) & 0xFF, UInt32(LMGetKbdType()),
                                  OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeys, chars.count, &length, &chars)
        }
        guard status == noErr else { return nil }
        return String(utf16CodeUnits: chars, count: length)
    }

    private static let layoutData: Data? = {
        let properties = [kTISPropertyInputSourceID as String: "com.apple.keylayout.US"] as CFDictionary
        guard let list = TISCreateInputSourceList(properties, true)?.takeRetainedValue() as? [TISInputSource], let source = list.first,
              let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        return Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
    }()
}

/// What's wrong with a shortcut overrides file, and on which line when that's known.
nonisolated struct ShortcutOverridesError: Error, Equatable, Sendable {
    let message: String
    var line: Int?

    init(_ message: String, line: Int? = nil) {
        self.message = message
        self.line = line
    }

    /// "Line 4: …", as Settings shows it.
    var text: String { line.map { "Line \($0): \(message)" } ?? message }
}

/// One `[[site]]` of the file: the page it's for, and the keys it hands to that page.
nonisolated struct ShortcutOverrideRule: Equatable, Sendable {
    let name: String
    /// A CSS selector: the rule is for a page whose top document has an element it finds.
    let match: String
    /// Patterns the whole address must fit one of, `*` for any run of characters; nil for any address.
    let url: [String]?
    /// Key pressed → key the page gets.
    let keys: [OverrideKey: OverrideKey]
    /// The line of its `[[site]]`, and of its `match`, for errors found later (a selector a page can't read).
    let line: Int
    let matchLine: Int

    /// What the page gets for this key press, if the rule lists it.
    func target(for event: NSEvent) -> OverrideKey? {
        keys.first { $0.key.matches(event) }?.value
    }

    /// Whether `address` fits `pattern` from start to end, `*` standing for any run of characters (none included).
    static func fits(_ address: String, pattern: String) -> Bool {
        let parts = pattern.components(separatedBy: "*")
        guard parts.count > 1 else { return address == pattern }
        var rest = Substring(address)
        guard let first = parts.first, rest.hasPrefix(first) else { return false }
        rest = rest.dropFirst(first.count)
        guard let last = parts.last else { return false }
        for middle in parts.dropFirst().dropLast() where !middle.isEmpty {
            guard let range = rest.range(of: middle) else { return false }
            rest = rest[range.upperBound...]
        }
        return rest.count >= last.count && rest.hasSuffix(last)
    }

    /// Whether this rule is for a page at `address` that its selector found something in.
    func fits(address: String, found: Bool) -> Bool {
        found && (url.map { $0.contains { Self.fits(address, pattern: $0) } } ?? true)
    }

    /// The first rule in the file that fits the page, given whether each one's selector found something.
    static func first(of rules: [ShortcutOverrideRule], address: String, found: [Bool]) -> ShortcutOverrideRule? {
        zip(rules, found).first { $0.0.fits(address: address, found: $0.1) }?.0
    }
}

/// Reads a shortcut overrides file: `[[site]]` tables in order, each checked, with the line of the first problem.
nonisolated enum ShortcutOverridesFile {
    private struct File: Decodable { var site: [Site]? }
    private struct Site: Decodable {
        var name: String?
        var match: String?
        var url: Patterns?
        var keys: [String: String]?
    }

    /// `url` as one pattern or a list of them.
    private struct Patterns: Decodable {
        let list: [String]
        init(from decoder: any Decoder) throws {
            if let one = try? decoder.singleValueContainer().decode(String.self) {
                list = [one]
                return
            }
            var container = try decoder.unkeyedContainer()
            var list: [String] = []
            while !container.isAtEnd { list.append(try container.decode(String.self)) }
            self.list = list
        }
    }

    static func parse(_ text: String) -> Result<[ShortcutOverrideRule], ShortcutOverridesError> {
        let lines = text.components(separatedBy: .newlines)
        let headers = lines.indices.filter { lines[$0].range(of: #"^\s*\[\[\s*site\s*\]\]"#, options: .regularExpression) != nil }.map { $0 + 1 }
        let file: File
        do {
            file = try TOMLDecoder().decode(File.self, from: text)
        } catch let error as DecodingError {
            return .failure(typeError(error, lines: lines, headers: headers))
        } catch {
            return .failure(syntaxError(String(describing: error)))
        }
        var rules: [ShortcutOverrideRule] = []
        for (index, site) in (file.site ?? []).enumerated() {
            let header = index < headers.count ? headers[index] : nil
            let end = index + 1 < headers.count ? headers[index + 1] - 1 : lines.count
            /// The first line of this site's table that holds `needle`: quoted as a TOML key or string first, so text
            /// in a comment or inside another key doesn't count, then as it is.
            func line(of needle: String) -> Int? {
                guard let header else { return nil }
                let escaped = needle.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
                let range = header...max(header, end)
                for form in ["\"\(escaped)\"", "'\(needle)'", needle] {
                    if let found = range.first(where: { $0 - 1 < lines.count && lines[$0 - 1].contains(form) }) { return found }
                }
                return header
            }
            let named = site.name.map { "“\($0)”" } ?? "Site \(index + 1)"
            for field in ["name", "match", "keys"] {
                let missing = switch field { case "name": site.name == nil; case "match": site.match == nil; default: site.keys == nil }
                if missing { return .failure(ShortcutOverridesError("\(named) has no \(field).", line: header)) }
            }
            guard let name = site.name, let match = site.match, let keyTable = site.keys else { continue }
            if match.trimmingCharacters(in: .whitespaces).isEmpty {
                return .failure(ShortcutOverridesError("\(named) has an empty match.", line: line(of: "match")))
            }
            var keys: [OverrideKey: OverrideKey] = [:]
            for (pressed, given) in keyTable.sorted(by: { $0.key < $1.key }) {
                for text in [pressed, given] {
                    switch OverrideKey.parse(text) {
                    case .failure(var error):
                        error.line = line(of: text)
                        return .failure(error)
                    case .success(let key) where key.isQuit:
                        return .failure(ShortcutOverridesError("⌘Q always quits Zigzag, so a rule can’t take it.", line: line(of: text)))
                    case .success: break
                    }
                }
                guard case .success(let from) = OverrideKey.parse(pressed), case .success(let to) = OverrideKey.parse(given) else { continue }
                if keys[from] != nil {
                    return .failure(ShortcutOverridesError("\(named) lists \(from) twice.", line: line(of: pressed)))
                }
                keys[from] = to
            }
            if let patterns = site.url?.list, patterns.isEmpty || patterns.contains(where: { $0.isEmpty }) {
                return .failure(ShortcutOverridesError("\(named) has an empty url.", line: line(of: "url")))
            }
            rules.append(ShortcutOverrideRule(name: name, match: match, url: site.url?.list, keys: keys, line: header ?? 0,
                                              matchLine: line(of: "match") ?? header ?? 0))
        }
        return .success(rules)
    }

    /// A value of the wrong kind (a number for `name`, a table for `url`), said in the file's terms, with the line
    /// of its field in its `[[site]]` where that can be found.
    private static func typeError(_ error: DecodingError, lines: [String], headers: [Int]) -> ShortcutOverridesError {
        let path: [any CodingKey]
        switch error {
        case .typeMismatch(_, let context), .valueNotFound(_, let context), .dataCorrupted(let context): path = context.codingPath
        case .keyNotFound(_, let context): path = context.codingPath
        @unknown default: path = []
        }
        let site = path.first { $0.stringValue == "site" } != nil ? path.compactMap(\.intValue).first : nil
        let field = path.last { $0.intValue == nil && $0.stringValue != "site" }?.stringValue
        let expected = switch field {
        case "url": "text or a list of text"
        case "keys": "a table of key = key, each key in quotes"
        case nil: "a [[site]] table"
        default: "text, in quotes"
        }
        var line: Int?
        if let site, site < headers.count {
            let end = site + 1 < headers.count ? headers[site + 1] - 1 : lines.count
            line = field.flatMap { field in (headers[site]...max(headers[site], end)).first { lines[$0 - 1].contains(field) } } ?? headers[site]
        }
        let place = site.map { "site \($0 + 1)" } ?? "the file"
        return ShortcutOverridesError("\(field.map { "“\($0)” in " } ?? "")\(place) should be \(expected).", line: line)
    }

    /// TOMLDecoder's message, "(Line 3) Ill-formed key.", as an error with its line.
    private static func syntaxError(_ description: String) -> ShortcutOverridesError {
        if let range = description.range(of: #"^\(Line (\d+)\) "#, options: .regularExpression) {
            let number = Int(description[range].filter(\.isNumber))
            return ShortcutOverridesError(String(description[range.upperBound...]), line: number)
        }
        return ShortcutOverridesError(description)
    }
}
