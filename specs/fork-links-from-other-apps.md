# Links from other apps (fork)

- Open a link from another app, a page from Finder, or a page handed off from another device, while its address is open in a tab of a normal window → that window comes forward on that tab, in that tab's space; no new tab, window, or Zigzag Mini. The page isn't reloaded.
  Test: ForkLinksFromOtherAppsTests.aLinkAlreadyOpenComesForwardOnItsTab
  Test: ForkLinksFromOtherAppsTests.aPageHandedOffComesForwardOnItsTab
- The same, with Settings › Zigzag Mini set to open links from other apps there → the open tab still wins.
  Test: ForkLinksFromOtherAppsTests.theOpenTabWinsOverZigzagMini
- The tab in another space, another profile, a minimized window, or a pinned page or favorite that's open → the same.
  Test: ForkLinksFromOtherAppsTests.aTabInAnotherSpaceComesForwardInItsSpace
  Test: ForkLinksFromOtherAppsTests.everyProfileAndOpenPinIsSearched
  Test: ForkLinksFromOtherAppsTests.aMinimizedWindowComesBack
- The same address, as the command bar's Switch to Tab has it → the #fragment, http or https, a leading www., and trailing slashes don't count; the rest of the path and the query do.
  Test: ForkLinksFromOtherAppsTests.theSameAddressIgnoresFragmentSchemeWWWAndSlash
- A tab a link from another app opened, its page since at another address on the same site (JupyterLab's `/lab?token=…` becomes `/lab/workspaces/auto-X`) → the same link still finds it, until the tab leaves that host and port or Zigzag quits.
  Test: ForkLinksFromOtherAppsTests.theAddressALinkOpenedWithFindsItsTabOnItsSite
  Test: ForkLinksFromOtherAppsTests.aPageThatChangedItsAddressComesForward
- The address open in several tabs → the window you used most recently, and in it the tab in front, then its space's tabs in sidebar order, then other spaces'.
  Test: ForkLinksFromOtherAppsTests.theFrontWindowAndItsSpaceComeFirst
- Open only in a private window, or not open at all → it opens as before: Zigzag Mini, its rule's space, or a new tab.
  Test: ForkLinksFromOtherAppsTests.privateWindowsAreNeverSearched
  Test: ForkLinksFromOtherAppsTests.aLinkNotOpenOpensAsBefore
- Zigzag launched by a link that goes to Zigzag Mini, its windows waiting until you ask → no tab is open yet, so it opens in Zigzag Mini.
  No test yet.
- Typed or chosen in the command bar, a link clicked in a page, a bookmark, or a link Zigzag hands to macOS and gets back → as upstream: a new tab, with Switch to Tab one row down in the command bar.
  Test: ForkLinksFromOtherAppsTests.linksFromInsideZigzagStillOpenATab
