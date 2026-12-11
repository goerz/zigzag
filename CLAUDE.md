# Zigzag (personal fork)

A personal fork of [ZigaoWang/zigzag](https://github.com/ZigaoWang/zigzag), a macOS browser in Swift 6 and AppKit on WebKit. The changes here are for the owner's own use and are not contributed upstream. Upstream moves fast (often more than a hundred commits a day), so every change should be easy to carry across a merge or rebase.

Build, install, and test through the Makefile; `make help` lists the targets. `CLAUDE.local.md` (git-ignored) holds what applies only to this computer.

## Branches and upstream

- `master` is the fork: all work happens there or on branches from it, and it is pushed to the `goerz` remote.
- `main` mirrors upstream's `main` (the `origin` remote). Never commit to it. `make upstream` fast-forwards it and lists upstream's new features and the files both sides changed.
- To update, merge `main` into `master` or rebase `master` on `main`, whichever the user asks for. Afterwards run `make project`, `make test`, and `make build`, and read upstream's changes to `specs/` for behavior that the fork's changes rely on.
- Never push to `origin`, and never open a pull request or an issue there. `gh` may pick upstream by default, so pass `--repo goerz/zigzag`.
- On a conflict in `Zigzag.xcodeproj/project.pbxproj`, don't merge by hand: `git checkout main -- Zigzag.xcodeproj/project.pbxproj`, then `make project`. Upstream often adds files to it by hand, with identifiers of its own, so unrelated entries change when it is regenerated. That is expected.

## Keeping the fork easy to merge

- Put new code in new files, and hook it into upstream's files with as few lines as possible. Don't reformat, rename, move, or tidy upstream's code, and don't fix an unrelated upstream bug in passing; mention it instead.
- Identity, signing, and entitlements are overridden in `Config/`, not edited in `project.yml`. Change `project.yml` only for what has to be there, such as a new target or package.
- One commit per logical change, with its specs and tests, so that it can be rebased, reverted, or dropped on its own.
- Don't touch `CHANGELOG.md`, `README.md`, the translations in `docs/i18n/`, `site/`, `.github/`, or the release scripts. They are upstream's, and conflict often.

## Specs

`specs/` says how Zigzag behaves today, one file per area and one line per behavior, each naming the test that checks it (`specs/README.md` has the format). Upstream mostly uses it as a record that protects existing behavior. In this fork it is also where a change starts:

1. Read the spec files for the area before changing it. Their lines are behavior to keep unless the user wants it changed.
2. Write the new or changed lines first, and agree on them with the user when the request leaves the behavior open.
3. Implement the change, with a test in `ZigzagTests/` for each line, and name that test in the line. `No test yet.` is for what can't reasonably be tested, not a placeholder.
4. Commit the spec lines, the code, and the tests together.

Where the lines go:

- Behavior that only the fork has goes in `specs/fork-<area>.md`, directly in `specs/` because `SpecLinksTests` doesn't look into subfolders. Its tests go in files of their own, `ZigzagTests/Fork<Area>Tests.swift`.
- Upstream behavior that the fork changes is edited in place in upstream's spec file, along with the test it names. A later conflict on that line is wanted: it shows that upstream changed the same behavior.
- A bug fix that restores what a line already says leaves the spec alone.

A feature that needs design before it can be put in lines gets a plan in `docs/plans/fork-<name>.md`, like upstream's plans there.

## Building and testing

- `make build` and `make install` make the Release app; `make debug` builds and launches "Zigzag Dev", a separate app with its own data. Try changes in Zigzag Dev. Run `make install` only when the user asks: it replaces the browser they are using.
- `make test ONLY="SuiteName OtherSuite"` while working, `make test` before a commit that changes code. Both run `scripts/test.sh`, which keeps the windows invisible and the passwords in memory. Logs are in `build/test-logs/`.
- `project.yml` is the source of truth for the Xcode project. Run `make project` (needs XcodeGen) after adding, removing, or renaming files, and commit the regenerated `Zigzag.xcodeproj` with them.
- Building from the Xcode window or with a bare `xcodebuild` bypasses the fork's configuration and tries to sign as upstream's team. Use `make`.

`make` writes `TEAM` and `BUNDLE_ID` from `local.mk` to `Config/Local.xcconfig`, and passes `Config/Fork.xcconfig` to `xcodebuild` in `XCODE_XCCONFIG_FILE`, where it wins over `project.yml`. `local.mk` and `Config/Local.xcconfig` are git-ignored. The fork is public: never put a team ID, an email address, a home directory path, or real browsing data in a tracked file or a commit message.

## How the fork's app differs from upstream's

- Sparkle is off. `Config/Fork.xcconfig` leaves out the update key, without which `Updater` never starts. With the key, the app would replace itself with upstream's next release. `make build` and `make check` fail if the key is there.
- Sync with iCloud and passkeys are unavailable, since only upstream's team can sign for their entitlements. The app checks for both at run time. `Config/Fork.entitlements` is `Zigzag/Zigzag.entitlements` without them; when upstream changes that file, bring the copy in step.
- Saved passwords are in a keychain group of the signing team, so the fork doesn't see the ones saved in the official app.
- The Release app uses the official app's data folder, `~/Library/Application Support/Zigzag` (spaces, tabs, history), but macOS keeps settings, cookies, and permissions by bundle identifier, so those start fresh. Only one of the two apps can run at a time.
- The bundle identifier has to end in `.dev` for Debug and must not for Release: `Zigzag/Support/Paths.swift` picks the data folder by it. The two XPC helpers keep upstream's identifiers, which the code connects to by name.

`make install` refuses to replace an app that this team didn't sign. `make install REPLACE=1` copies the data folder to `Zigzag (before fork <date>)` beside it, moves the official app to the Trash, and installs the fork.

## Code

Follow "Code style", "Tests", and "Behavior" in `CONTRIBUTING.md`, and `Zigzag/Design/DESIGN.md` for anything visible. In short: match the surrounding code, use the drawn controls in `Zigzag/Design` and the values in `Tokens.swift` rather than stock AppKit controls, check light and dark, keep debug code in `#if DEBUG`, and use only made-up data in tests.

The rest of `CONTRIBUTING.md` is about contributing upstream and doesn't apply here: issues, pull requests, changelog lines, and translations. Two differences matter in code:

- New text still goes through `String(localized: "…", comment: "…")`, in English only. Don't run `scripts/sync-strings.sh`: a string missing from `Localizable.xcstrings` shows in English, and upstream changes that file all the time.
- Upstream's settled decisions, such as having no built-in AI assistant, don't bind the fork.

Commit messages use upstream's prefixes without a scope (`feat:`, `fix:`, `docs:`, `test:`, `chore:`), and no issue numbers.
