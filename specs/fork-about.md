# About (fork)

- About Zigzag, in a build made with `make` → a Fork row under Source Code, its quiet text the fork's repository and the commit the build came from ("owner/zigzag · 216068d8", with "-dirty" after the commit if there were uncommitted changes), and it opens the repository in a tab.
  Test: ForkAboutTests.aboutShowsTheForkUnderSourceCode
  Test: ForkAboutTests.theForkRowNamesTheRepositoryAndCommit
- About Zigzag, in a build without the fork's details (from the Xcode window, or upstream's own) → no Fork row; the list is upstream's five rows.
  Test: ForkAboutTests.withoutForkDetailsThereIsNoForkRow
