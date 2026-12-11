import Testing
@testable import Zigzag

/// About names the fork a build came from, under Source Code, and only when the build knows it.
@MainActor struct ForkAboutTests {
    /// `make test` builds with the fork's details, so the row is there.
    @Test func aboutShowsTheForkUnderSourceCode() throws {
        let fork = try #require(ForkInfo.current)
        let rows = AboutWindowController.debugRows()
        let source = try #require(rows.firstIndex { $0.0 == "Source Code" })
        #expect(rows.count == 6)
        #expect(rows[source + 1].0 == "Fork")
        #expect(rows[source + 1].1 == fork.detail)
        #expect(fork.url.absoluteString == "https://github.com/\(fork.repository)")
    }

    @Test func theForkRowNamesTheRepositoryAndCommit() throws {
        let fork = try #require(ForkInfo(info: ["ZigzagForkRepository": "someone/zigzag", "ZigzagForkCommit": "1234abcd-dirty"]))
        #expect(fork.detail == "someone/zigzag · 1234abcd-dirty")
        #expect(fork.url.absoluteString == "https://github.com/someone/zigzag")
    }

    /// Build settings that aren't set expand to empty values in Info.plist.
    @Test func withoutForkDetailsThereIsNoForkRow() {
        #expect(ForkInfo(info: nil) == nil)
        #expect(ForkInfo(info: [:]) == nil)
        #expect(ForkInfo(info: ["ZigzagForkRepository": "", "ZigzagForkCommit": ""]) == nil)
        #expect(ForkInfo(info: ["ZigzagForkRepository": "someone/zigzag", "ZigzagForkCommit": ""]) == nil)
    }
}
