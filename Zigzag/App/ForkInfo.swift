import Foundation

/// The fork a build came from, for the Fork row in About: its repository on GitHub ("owner/repo") and the commit.
/// The fork's Makefile writes both into Info.plist from git; a build made any other way has neither, and no row.
struct ForkInfo: Equatable {
    let repository: String
    let commit: String
    let url: URL

    init?(info: [String: Any]?) {
        let value = { (key: String) in (info?[key] as? String)?.trimmingCharacters(in: .whitespaces) ?? "" }
        let repository = value("ZigzagForkRepository"), commit = value("ZigzagForkCommit")
        guard !repository.isEmpty, !commit.isEmpty, let url = URL(string: "https://github.com/\(repository)") else { return nil }
        self.repository = repository
        self.commit = commit
        self.url = url
    }

    static let current = ForkInfo(info: Bundle.main.infoDictionary)

    static var title: String { String(localized: "Fork", comment: "Row in the About window, under Source Code: the fork of Zigzag this build came from.") }

    /// The row's quiet text: "owner/zigzag · 216068d8".
    var detail: String { "\(repository) · \(commit)" }
}
