# Notch Hub: project notes for Claude

Personal macOS notch app, forked from [Boring Notch](https://github.com/TheBoredTeam/boring.notch) (GPL-3.0). Single user, runs locally, not distributed.

- Product brief (source of truth for scope): `docs/PRODUCT_BRIEF.md`
- Design notes and mockup link: `docs/DESIGN.md`

## The owner

New to GitHub and Xcode. Explain each git/GitHub step in one plain line as you do it. Keep explanations short; skip basics of product thinking.

## Where code goes

- **Our code lives in `boringNotch/NotchHub/`**, one folder per module: `Music/`, `Things/`, `Focus/`, `Meetings/`, `Guard/`, `Tray/`, `Clipboard/`, `Shared/`.
- Touch upstream files only where we must hook in (e.g. `MediaControllers/SpotifyController.swift` `setFavorite`, tab enums, `NotchHomeView.swift`). Keep those edits small and marked `// NotchHub:` so upstream syncs stay easy.
- `boringNotch/NotchHub/` is a synchronized folder in the Xcode project: new files under it are compiled automatically, no `project.pbxproj` edits needed. The rest of `boringNotch/` uses classic groups, so a new file outside `NotchHub/` must be added to `project.pbxproj`.

## Rules

- **Secrets never go in git.** Spotify refresh token and Notion token live in the macOS Keychain. Build-time IDs (e.g. Spotify Client ID) go in `Secrets.xcconfig`, which is gitignored.
- **Pull requests target this fork's `main` (`flyingcoral/notch.hub`), never `TheBoredTeam/boring.notch`.** Ignore the upstream PR template and its "target dev" rule; that's for upstream contributors.
- One branch + PR per milestone (`m1/shell`, `m2/music`, …). The owner reviews and merges on GitHub.
- GitHub Actions are on, for build checks only: the "Build for macOS" workflow compiles each push and PR. Keep upstream release/nightly workflows disabled (they need secrets we don't have). Ask before merging or pushing to `main`.
- Building needs a Mac with Xcode: sign with the owner's Personal Team and a personal bundle ID; never commit `DEVELOPMENT_TEAM` or bundle ID changes.
- Syncing upstream: GitHub's "Sync fork" button, or `git fetch upstream && git merge upstream/main` on a branch, then PR.

## Milestones

| # | Milestone | Status |
|---|---|---|
| M0 | Setup: fork, docs, stock build runs on the Mac | In progress |
| M1 | Shell: Home row + pill nav + closed-notch live state (dummy data) | In review (PR #3) |
| M2 | Music: Spotify Web API heart, playlists, repeat-one | — |
| M3 | Today: Things 3 list, tag filters, tick-off, Focus button | — |
| M4 | Focus: profiles 25/5 + 50/10, categories, notes, Notion log | — |
| M5 | Meetings: countdown, Join, Join + Granola | — |
| M6 | Guard & Privacy: Focus Guard, Stealth, Meeting mode, Quiet 1h | — |
| M7 | Tray: Downloads + Google Drive columns on the Shelf | — |
| M8 | Clipboard: history, search, pin, ⌥⌘V | — |

Update this table in each milestone PR.
