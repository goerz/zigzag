# Bars in the page's color (fork)

- Settings › Appearance › Bars in the page's color on (the default) → the address bar above the page, and the bookmarks bar under it, take the page's color as the top of its card, as before.
  Test: ForkBarColorTests.onTheBarsTakeThePagesColorAsBefore
- Off → both are on the window's frame in the sidebar's color, as over Settings with Borderless page on, and the page's card starts under them. Their icons and text are the frame's.
  Test: ForkBarColorTests.offTheBarsAreOnTheFrameAndTheCardStartsUnderThem
- Off with Borderless page off → the bars start at the window's top, as with Borderless page on, and the card keeps its margin on its other three sides. Settings, PDFs, and Reader look the same as web pages.
  Test: ForkBarColorTests.offFramedTheBarsStartAtTheWindowsTopAndTheCardKeepsItsMargins
- The row is under Bookmarks bar and shows only while Address bar above the page is Autohide or Always. With the address in the sidebar the setting changes nothing: a bookmarks bar alone is on the frame, and the bar a page's tools bring keeps the page's color.
  Test: ForkBarColorTests.theRowIsUnderBookmarksBarWhileTheAddressBarIsAbove
  Test: ForkBarColorTests.offTheBarsAreOnTheFrameAndTheCardStartsUnderThem
- Turned on or off → every window changes at once, without reloading.
  Test: ForkBarColorTests.turnedOnOrOffEveryWindowChangesAtOnce
