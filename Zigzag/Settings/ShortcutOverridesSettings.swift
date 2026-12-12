import AppKit
import UniformTypeIdentifiers

/// Settings › Shortcuts › Shortcut Overrides (fork): the path of the rules file, typed or chosen, and under it what
/// reading it gave: how many sites, or what's wrong and on which line.
@MainActor
enum ShortcutOverridesSettings {
    /// The row, at the end of the shortcuts' boxes. `changed` lays the page out again when the row's height changes.
    static func row(changed: @escaping () -> Void) -> FormRow {
        let control = FileControl()
        let row = FormRow(title: String(localized: "Shortcut Overrides", comment: "A setting in Settings › Shortcuts (fork): a file of rules that hand chosen keys to sites."),
                          detail: detail(for: ShortcutOverrides.shared.status), control: control)
        row.keywords = String(localized: "toml rules site jupyter pluto keys pass page override", comment: "Words that find the Shortcut Overrides setting with Find a setting in Settings. Not shown.")
        control.row = row
        control.changed = changed
        return row
    }

    /// What the line under the path says.
    static func detail(for status: ShortcutOverrides.Status) -> String {
        switch status {
        case .off:
            String(localized: "A TOML file of rules that hand chosen keys to sites, such as ⇧⌘] to JupyterLab. Empty for none.",
                   comment: "Under Shortcut Overrides in Settings › Shortcuts (fork), with no file set.")
        case .reading:
            String(localized: "Reading…", comment: "Under Shortcut Overrides in Settings › Shortcuts (fork), while the file is read.")
        case .missing:
            String(localized: "File not found. No rules are used.", comment: "Under Shortcut Overrides in Settings › Shortcuts (fork): there's no file at the path.")
        case .unreadable(let reason):
            String(localized: "Zigzag can’t read this file, so no rules are used: \(reason)",
                   comment: "Under Shortcut Overrides in Settings › Shortcuts (fork): the file is there but can't be read. The reason follows.")
        case .invalid(let error):
            String(localized: "No rules are used until this is fixed. \(error.text)",
                   comment: "Under Shortcut Overrides in Settings › Shortcuts (fork): the file has an error, given after it with its line, like “Line 4: …”.")
        case .ready(let sites):
            sites == 1 ? String(localized: "1 site", comment: "Under Shortcut Overrides in Settings › Shortcuts (fork): the file has rules for one site.")
                : String(localized: "\(sites) sites", comment: "Under Shortcut Overrides in Settings › Shortcuts (fork): how many sites the file has rules for.")
        }
    }

    /// The path field and Choose…, side by side. It keeps the row's line under the path in step with the file.
    private final class FileControl: NSView {
        weak var row: FormRow?
        var changed: (() -> Void)?
        private let field = FilledField(placeholder: String(localized: "~/path/to/overrides.toml", comment: "Placeholder of the path field of Shortcut Overrides in Settings › Shortcuts (fork)."))
        private let choose = PillButton(title: String(localized: "Choose…", comment: "Button beside the path of Shortcut Overrides in Settings › Shortcuts (fork): opens the open panel."))
        private var token: SignalToken?
        private static let fieldWidth: CGFloat = 240

        init() {
            super.init(frame: .zero)
            field.isOutlined = true
            field.stringValue = ShortcutOverrides.shared.path
            if case .invalid = ShortcutOverrides.shared.status { field.isInvalid = true }
            field.field.setAccessibilityLabel(String(localized: "Shortcut overrides file", comment: "VoiceOver name of the path field in Settings › Shortcuts (fork)."))
            field.field.target = self
            field.field.action = #selector(commit)
            field.field.cell?.sendsActionOnEndEditing = true
            choose.onClick = { [weak self] _ in self?.pick() }
            addSubview(field)
            addSubview(choose)
            token = ShortcutOverrides.shared.changed.observe { [weak self] in self?.refresh() }
            frame.size = intrinsicContentSize
        }

        required init?(coder: NSCoder) { fatalError() }

        override var intrinsicContentSize: NSSize {
            NSSize(width: Self.fieldWidth + Tokens.Space.x2 + choose.intrinsicContentSize.width, height: Tokens.Page.controlHeight)
        }

        override var fittingSize: NSSize { intrinsicContentSize }

        override func layout() {
            super.layout()
            let height = Tokens.Page.controlHeight
            field.frame = NSRect(x: 0, y: round((bounds.height - height) / 2), width: Self.fieldWidth, height: height)
            let size = choose.intrinsicContentSize
            choose.frame = NSRect(x: field.frame.maxX + Tokens.Space.x2, y: round((bounds.height - size.height) / 2), width: size.width, height: size.height)
        }

        @objc private func commit() {
            ShortcutOverrides.shared.path = field.stringValue
        }

        private func pick() {
            let panel = NSOpenPanel()
            panel.canChooseFiles = true
            panel.canChooseDirectories = false
            panel.allowsMultipleSelection = false
            panel.allowedContentTypes = [UTType(filenameExtension: "toml"), .plainText].compactMap { $0 }
            panel.prompt = String(localized: "Choose", comment: "Button of the open panel that picks the shortcut overrides file (fork).")
            panel.choose(on: window) { [weak self] url in
                guard let url, let self else { return }
                self.field.stringValue = (url.path as NSString).abbreviatingWithTildeInPath
                self.commit()
            }
        }

        private func refresh() {
            if field.field.currentEditor() == nil { field.stringValue = ShortcutOverrides.shared.path }
            guard let row else { return }
            let width = row.frame.width
            let before = row.height(for: width)
            row.detailText = ShortcutOverridesSettings.detail(for: ShortcutOverrides.shared.status)
            field.isInvalid = { if case .invalid = ShortcutOverrides.shared.status { return true }; return false }()
            if row.height(for: width) != before { changed?() }
        }
    }
}
