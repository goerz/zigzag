import AppKit

/// Settings › Appearance › Bars in the page’s color (fork). On, upstream's look: the address bar above the page, and
/// the bookmarks bar under it, take the page's color as the top of its card. Off, both stay on the window's frame in
/// the sidebar's color, and the page's card starts under them; framed (Borderless page off), the bars then start at
/// the window's top, as borderless, so Settings, PDFs and Reader look the same as web pages.
///
/// `BrowserRootView` reads it through `forkBarsOnFrame` in three lines: `topBarInset`, `barColor(over:)`, and The
/// Whole Screen's ground in `refreshBarPaint`.
@MainActor
enum ForkBarColor {
    static let key = "forkBarsInPageColor"

    /// On unless turned off in Settings. Changing it lays out every window again, as Borderless page does, which
    /// repaints the bars without reloading anything.
    static var isOn: Bool {
        get { isOn(in: .standard) }
        set {
            UserDefaults.standard.set(newValue, forKey: key)
            NotificationCenter.default.post(name: BrowserRootView.borderlessChanged, object: nil)
        }
    }

    static func isOn(in defaults: UserDefaults) -> Bool { defaults.object(forKey: key) as? Bool ?? true }

    /// The row only matters while there's an address bar above the page: a bookmarks bar alone is always on the frame.
    static func rowShown(for place: AddressBarPlace) -> Bool { place != .off }
}

extension BrowserRootView {
    /// The bars are on the window's frame: the setting off, while the bar above the page holds the address. A bar
    /// there for a page's tools alone, with the address in the sidebar, keeps upstream's look, as the setting's row
    /// is hidden then.
    var forkBarsOnFrame: Bool { !ForkBarColor.isOn && barHoldsAddress }
}

/// The row in Settings › Appearance, under Bookmarks bar. It keeps its switch and whether it shows in step by itself.
@MainActor
enum ForkBarColorSettings {
    /// `changed` lays the page out again when the row comes or goes.
    static func row(changed: @escaping @MainActor () -> Void) -> FormRow {
        let toggle = Toggle(isOn: ForkBarColor.isOn)
        toggle.onChange = { on in ForkBarColor.isOn = on }
        let row = FormRow(title: String(localized: "Bars in the page’s color", comment: "A setting in Settings › Appearance (fork), under Bookmarks bar: the address bar and the bookmarks bar take the page's background color."),
                          detail: String(localized: "The address bar and the bookmarks bar take the page’s background color, as the top of the page. Turned off, they stay on the window’s frame, like the sidebar.",
                                         comment: "Explanation under “Bars in the page’s color” in Settings › Appearance (fork)."),
                          control: toggle)
        row.keywords = String(localized: "address bar bookmarks bar toolbar color colour tint background page frame glass", comment: "Words that find the Bars in the page’s color setting with Find a setting in Settings (fork). Not shown.")
        row.isAvailable = ForkBarColor.rowShown(for: BrowserRootView.addressBarPlace)
        let center = NotificationCenter.default
        let tokens = [
            center.addObserver(forName: BrowserRootView.addressPlaceChanged, object: nil, queue: .main) { [weak row] _ in
                MainActor.assumeIsolated {
                    guard let row else { return }
                    let shown = ForkBarColor.rowShown(for: BrowserRootView.addressBarPlace)
                    guard row.isAvailable != shown else { return }
                    row.isAvailable = shown
                    changed()
                }
            },
            center.addObserver(forName: BrowserRootView.borderlessChanged, object: nil, queue: .main) { [weak toggle] _ in
                MainActor.assumeIsolated { toggle?.isOn = ForkBarColor.isOn }
            },
        ]
        objc_setAssociatedObject(row, &observersKey, Observers(tokens), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return row
    }

    nonisolated(unsafe) private static var observersKey: UInt8 = 0
}

/// The row's observers, kept with it (FormRow is final) and removed when it goes.
private final class Observers: NSObject {
    nonisolated(unsafe) private let tokens: [any NSObjectProtocol]
    init(_ tokens: [any NSObjectProtocol]) { self.tokens = tokens }
    deinit { tokens.forEach(NotificationCenter.default.removeObserver) }
}
