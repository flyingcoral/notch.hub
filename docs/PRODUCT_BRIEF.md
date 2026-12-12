# Notch Hub — Product Brief (v1)

*Working name. Status: **approved v4**. Last updated: 2026-12-12.*

---

## 1. One-line summary

A personal macOS notch app, **forked from Boring Notch**, that puts the four things you glance at all day in one place: what's playing (with heart / playlist / repeat), today's Things 3 tasks, a pomodoro timer that logs to Notion, and a countdown to your next meeting with one-click join + notes.

## 2. Why build instead of buy

| Option | Music actions | Things 3 | Pomodoro → Notion | Meeting join + notes | Verdict |
|---|---|---|---|---|---|
| Boring Notch (today) | Play/pause/skip only | ✗ | ✗ | Calendar view only | Good base, missing your workflow |
| Alcove (paid) | Play/pause/skip | ✗ | ✗ | Partial | Polished, closed, not extensible |
| **Fork Boring Notch** | Full (via Spotify API) | ✓ | ✓ | ✓ | **Chosen**: notch shell is solved, effort goes into your features |

Licence: Boring Notch is open source under GPL-3.0 (verified in the repo, Dec 2026; actively maintained, last merge 31 Oct 2026, requires macOS 14+). Fine for personal use and for sharing as open source; not compatible with ever selling it as a closed app. You confirmed personal-only.

**Design reference:** NotchNook (closed-source, paid). Used for interaction and layout ideas only; we don't copy its code, art or branding. Patterns borrowed are in section 5. Mockup: [Notch Hub v1 mockup](https://claude.ai/artifact/7FtkB41CNCn5Vc8Fd5sr57).

## 3. Goals and non-goals

**Goals (v1)**
1. Replace Boring Notch as your daily driver within 2 weeks of v1.
2. Any core action in ≤2 clicks from the closed notch: heart a song, add to playlist, tick a task, start a focus session.
3. Every pomodoro lands in Notion automatically, with category, notes and linked task.

**Non-goals (v1)**
- Reading other apps' notifications (no public macOS API; hacks are fragile).
- Apple Music support.
- Slack / Gmail / WhatsApp alerts.
- App Store distribution or code signing for other users.

## 4. Users and context

Single user: you, on a notched MacBook, macOS 15+. Sometimes on external monitors (no notch) — v1 shows a slim top-centre bar there; polish is v1.1.

## 5. Information architecture

**Closed notch (always visible) — "live state" priority order:**
1. Pomodoro running → category colour dot + countdown (e.g. `● 18:42`)
2. Meeting starts in ≤10 min → `Meet in 6m`
3. Spotify playing → album art (left) + animated bars (right)
4. Nothing → hidden / stock notch

**Expanded notch (hover to open, click-away to close):**

- **Home** = one glanceable row of four panes separated by thin dividers: **Music · Focus · Today · Next meeting**. Most days you never leave Home.
- **Pill nav** floating under the notch for detail views: Home · Music · Today · Focus · Calendar · Tray · Clipboard.
- **Fixed height, scroll inside:** the expanded notch never grows past a set height (~360 pt of content). Long lists (playlists, tasks, agenda, files, clipboard) scroll within their column, so the notch doesn't jump in size as content changes.

| View | Contents |
|---|---|
| **Home** | Compact version of each pane (see mockup) |
| **Music** | Full player, all playlists, lyrics (v1.1) |
| **Today** | Full Things Today list, tag filters |
| **Focus** | Timer, profiles, categories, notes, today's sessions |
| **Calendar** | Agenda list with colour bars + month grid with event dots |
| **Tray** | Files tray (6.7) |
| **Clipboard** | Clipboard history (6.8) |

**Patterns borrowed from NotchNook vs. changed:**

| Borrowed | Changed |
|---|---|
| Wide single-row dashboard with dividers | Notification card → replaced by Next meeting + Join |
| Floating pill nav below the notch | Duration ruler slider → replaced by two profile buttons (fewer decisions); ruler possible for Custom in v1.1 |
| Big tabular-digit timer, Focus/Break pills | Timer colour = category colour |
| Week strip with today highlighted; agenda + month grid | Things 3 pane added (not in NotchNook) |
| Dashed drop-zone Files tray | Tray also shows recent Downloads and a pinned Google Drive folder |

Global keyboard shortcut (default `⌥⌘N`) toggles the expanded view; `⌥⌘F` starts/pauses focus.

## 6. Feature specs

### 6.1 Music (Spotify)

| Capability | v1 | How |
|---|---|---|
| Track, artist, art, progress | ✓ | Spotify desktop AppleScript (local, no login) |
| Play / pause / next / previous | ✓ | AppleScript |
| **Heart → Liked Songs** (toggle, shows filled state) | ✓ | Spotify Web API |
| **Add to playlist**: 3 pinned playlists as one-tap buttons + "More…" searchable list of your playlists | ✓ | Web API |
| **Repeat**: cycle off → repeat context → **repeat one song** | ✓ | Web API (`/me/player/repeat`, states `off` / `context` / `track`) |
| Shuffle toggle | ✓ | AppleScript |
| Synced lyrics (line-by-line) | **v1** (already in Boring Notch) | LRCLIB (free, no key) — existing code, we restyle it |

**Spotify API constraints (fact, as of Feb 2026 changes):** developer-mode apps now require the app owner to have **Spotify Premium**, are limited to one Client ID per developer and 5 authorised users, and have a reduced set of endpoints. For a single-user personal app this is fine, but if Premium lapses the integration stops working. Exact endpoint paths will be checked against Spotify's migration guide at build time. Sources: [Spotify developer blog](https://developer.spotify.com/blog/2026-02-06-update-on-developer-access-and-platform-security), [migration guide](https://developer.spotify.com/documentation/web-api/tutorials/february-2026-migration-guide), [TechCrunch](https://techcrunch.com/2026/02/06/spotify-changes-developer-mode-api-to-require-premium-accounts-limits-test-users/).

Auth: one-time Spotify login (OAuth PKCE, no secret stored in the app); refresh token in macOS Keychain.

### 6.2 Today (Things 3)

| Capability | v1 | How |
|---|---|---|
| Show Today + This Evening, in Things order | ✓ | Things AppleScript |
| Show project/area label and tags per task | ✓ | AppleScript |
| **Tag filter chips** (e.g. `Work` `Personal` `Deep`) — tap to filter, tap again to clear | ✓ | Local filter |
| Tick a task complete (with undo for 5 s) | ✓ | AppleScript |
| Add/remove tags on a task | ✓ | AppleScript |
| Quick-add to Inbox (title only) | ✓ | `things:///add` URL scheme |
| "▶ Focus" button on a task → starts pomodoro with task as title | ✓ | Internal |
| Defer / reschedule | v1.1 | — |

Refresh: on expand + every 60 s. Works only on the Mac running Things (no Things cloud API — fact).

### 6.3 Focus (Pomodoro)

**Profiles** (pick one first, then a category; both remembered as last used):

| Profile | Work | Short break | Long break | Long break after |
|---|---|---|---|---|
| **Sprint** | 25 min | 5 min | 15 min | 4 sessions |
| **Deep** | 50 min | 10 min | 20 min | 2 sessions |
| Custom (add your own) | any | any | any | any |

**Categories** (editable, each with a colour): Deep Work · Meetings Prep · Email & Admin · Learning · Personal

Flow:
1. Start from Focus tab (free text title) or from a Things task (title + link prefilled).
2. Pick **profile** (two big buttons: `25/5` and `50/10`), then **category**. Optional notes field — editable during and after the session.
3. Closed notch shows countdown in the category colour.
4. End states: **Completed**, **Stopped early** (asks "why?" — optional one-liner), **Extended +5**.
5. On end → write a row to Notion. If offline, queue locally and retry.

**Notion database ("Focus Log")** — I can create this in your workspace for you:

| Property | Type |
|---|---|
| Title | Title |
| Profile | Select: Sprint / Deep / Custom |
| Category | Select |
| Start / End | Date (with time) |
| Planned min / Actual min | Number |
| Outcome | Select: Completed / Stopped early / Extended |
| Notes | Text |
| Things task | URL (`things:///show?id=…`) |

Weekly stats: use Notion views (by category, by day) in v1; in-app stats are v1.1.

Auth: Notion internal integration token in Keychain, database shared with that integration.

### 6.4 Next meeting

| Capability | v1 | How |
|---|---|---|
| Next event today: title, time, countdown | ✓ | macOS Calendar (EventKit) — **assumes your Google calendar is added to macOS Calendar** |
| Ignore all-day, declined and "Focus"/"Hold" blocks | ✓ | Rules in settings |
| Detect video link (Meet, Zoom, Teams) in URL / location / notes | ✓ | Regex |
| **Join** button → opens link | ✓ | — |
| **Join + Notes** → opens link and launches notes app | ✓ | Granola: `granola://new-document` (documented, [Granola docs](https://www.granola.ai/docs/docs/integrations/urls)); Wispr Flow: launches the app *(no documented deep link — speculation that one exists)* |
| Heads-up: notch pulses at T-5 min | ✓ | — |

Note: Granola documents a "new note" link but **no link to start recording a specific meeting**; Granola's own pre-meeting prompt still does that.

### 6.5 Focus Guard (nudge when working without a pomodoro)

**Rule:** if you've been actively using the Mac for **5 minutes** with no pomodoro running and you're not in a meeting, nudge.

| Signal | How it's detected | Confidence |
|---|---|---|
| "Actively using the Mac" | Keyboard/mouse input within the last 60 s (system idle timer); paused when screen is locked or asleep | Fact: public API |
| "Pomodoro running" | Internal state; breaks count as covered until they overrun by 5 min ("Break's over") | — |
| "In a meeting" — scheduled | Calendar event in progress **with at least one other attendee** (so solo blocks don't count) | Fact: EventKit exposes attendees |
| "In a meeting" — ad hoc | **Microphone or camera in use** by any app (catches unscheduled calls, Slack huddles, Granola recording) | Fact: public CoreAudio / CoreMediaIO properties; behaviour to verify on your Mac |
| When | **Always on**, every day, any hour (no working-hours limit) | — |

**Nudge UX (escalating, never a modal):**
1. At 5 min: notch gently expands — *"5 min without a focus session"* → buttons `25/5` · `50/10` · `Not now (15 min)`. Starting prefills category from the last session.
2. At 15 min still ignored: one macOS notification with the same buttons.
3. After that: silent until the next activity block. No nagging loops.

Switching it off: **Pause 1h** (one click in the Focus view or menu-bar icon; resumes automatically, countdown shown), **Pause until tomorrow** (for evenings), or Quiet 1h below, which also pauses it.
Logged to Notion as untracked time: v1.1 (daily summary row).

### 6.6 Privacy & Quiet mode

**Reality check (fact):** macOS has no public API to reliably hide a window from screen sharing. The old flag (`sharingType = .none`) is ignored by ScreenCaptureKit, which Zoom/Meet/Teams use on macOS 15+, and Apple's developer support says there is no public API for this. So "never visible to anyone" can't be guaranteed technically. Sources: [Apple Developer Forums #792152](https://developer.apple.com/forums/thread/792152), [#859592](https://developer.apple.com/forums/thread/859592).

What we do instead — three layers:

| Layer | Behaviour | Default |
|---|---|---|
| **1. Stealth by default** | Closed notch shows nothing personal: no album art, task names or meeting titles. Only a neutral dot/timer. Details appear on hover/hotkey only. | On |
| **2. Auto Meeting mode** | When "in a meeting" (calendar or mic/camera in use, as above): notch goes **fully black** (blends with the physical notch), hover-to-expand disabled, no pulses or nudges. Hotkey still opens it. | On |
| **3. Quiet 1h (one click or `⌥⌘H`)** | Hides the notch completely, pauses Focus Guard, and turns on macOS **Do Not Disturb for 1 hour** via a Shortcut the app runs. Menu-bar icon shows remaining time; click to end early. | — |

Do Not Disturb note: apps can't toggle Focus directly; we run a one-time Shortcut you create ("Notch Quiet" → *Set Focus: Do Not Disturb until…*). Setup is 1 minute and I'll give exact steps *(inference: works via the `shortcuts` command line; verify on your Mac)*.

Practical tip that beats all of the above: **share a window, not your whole screen** — then nothing in the notch area is ever captured.

### 6.7 Files tray

| Capability | v1 | How |
|---|---|---|
| Drop zone: drag files in to park them; stays until cleared | ✓ | Extends Boring Notch's existing Shelf (verified) |
| **Recent Downloads**: last 10 files, newest first, updates live | ✓ | Watches `~/Downloads` (one-time folder permission) |
| **Pinned Google Drive folder(s)**: browse and pick files | ✓ | Google Drive for desktop exposes Drive as a local folder under `~/Library/CloudStorage/` — you pick the folder once *(assumes Drive for desktop is installed)* |
| **Share**: drag out into Slack / Mail / WhatsApp / browser upload | ✓ | Standard drag and drop |
| Share menu: AirDrop, Messages, Mail | ✓ | macOS share sheet |
| Quick Look (space), Copy, Reveal in Finder | ✓ | — |
| Copy Google Drive share link | v1.1 | Needs Google Drive API login |

### 6.8 Clipboard history

Separate view from the Files tray: the tray is for sharing files, the clipboard for re-pasting what you copied. Hotkey `⌥⌘V` opens it directly.

| Capability | v1 | How |
|---|---|---|
| History of everything copied: text, links, images, code, files | ✓ | Watches the system clipboard for changes (public API) |
| Search + filter by type (Text, Link, Image, File) | ✓ | Local |
| Shows source app and time | ✓ | Frontmost app at copy time |
| Click / ↵ → copies it back to the clipboard | ✓ | No extra permission |
| "Paste into app" (pastes straight into the app you were in) | Optional setting | Needs Accessibility permission, so off by default |
| Pin items (kept forever) | ✓ | — |
| Retention: last 200 items, 30 days | ✓ | Editable |
| Never saves password-manager items; exclude apps (e.g. banking) | ✓ | Respects the "concealed" clipboard marker password managers set *(inference: widely used convention, verify with your password manager)* |
| Stored only on this Mac | ✓ | Local database, cleared with one button |

### 6.9 Settings

Single settings window: Spotify login, pinned playlists, tray folders, Notion token + database, pomodoro profiles and categories, Focus Guard (threshold, pause options), privacy layers, calendar rules, notes app (Granola / Wispr Flow), shortcuts, launch at login.

## 7. Technical approach

- **Stack:** Swift + SwiftUI, inherited from Boring Notch. Built in Xcode on your Mac; run locally, no paid Apple Developer account needed.
- **Structure:** each feature is a self-contained module (`MusicModule`, `ThingsModule`, `FocusModule`, `MeetingModule`) behind a common "live state" interface the closed notch reads from. Keeps our code separate from upstream so we can still pull Boring Notch updates.
- **Permissions requested on first use:** Automation (Spotify, Things), Calendar, Downloads folder (tray), your chosen Drive folder. Accessibility only if you turn on "Paste into app". No Screen Recording or Full Disk Access needed.
- **Secrets:** Keychain only. Nothing secret committed to GitHub (enforced via `.gitignore`).

## 8. Milestones

| # | Milestone | Done when |
|---|---|---|
| M0 | Setup | GitHub account, Xcode installed, Boring Notch forked to your GitHub, stock build runs on your Mac |
| M1 | Shell | Home row + pill nav + closed-notch live state, wired with dummy data (matches mockup) |
| M2 | Music | Heart, add to pinned playlists, repeat-one working against your Spotify |
| M3 | Today | Things Today list with tag filters, tick-off, Focus button |
| M4 | Focus | Profiles (25/5, 50/10) + categories + notes, rows appearing in Notion |
| M5 | Meetings | Countdown, Join, Join + Notes |
| M6 | Guard & Privacy | Focus Guard nudges, Stealth, auto Meeting mode, Quiet 1h |
| M7 | Tray | Drop zone, recent Downloads, pinned Drive folder, share actions |
| M8 | Clipboard | History, search, pin, privacy exclusions, `⌥⌘V` |
| v1.1 | Polish | External-monitor bar, in-app stats, defer tasks, Copy Drive link |

Each milestone = one GitHub branch + pull request, so you learn the loop: branch → commit → push → PR → merge.

### What the fork already gives us (verified in code)

| Area | Status in Boring Notch | Our work |
|---|---|---|
| Notch window, hover/expand, tabs (Home, Shelf) | Done | Add our views + pill nav |
| Spotify playback via AppleScript | Done (`SpotifyController`) | `setFavorite` is an empty placeholder: we plug the Web API in there |
| Synced lyrics via LRCLIB | Done | Restyle only |
| Shelf (file tray) | Done | Add Downloads + Drive columns |
| Calendar component | Exists | Add Join / Granola, meeting detection |
| Things, Pomodoro, Notion, Focus Guard, Clipboard | — | Build new |

## 9. Risks

| Risk | Likelihood | Mitigation |
|---|---|---|
| Spotify further restricts dev-mode endpoints | Medium | Playback controls stay on local AppleScript; only heart/playlist/repeat depend on API |
| macOS update breaks now-playing workaround | Medium (inference) | For Spotify we read AppleScript directly, not the system now-playing API |
| Boring Notch upstream changes conflict with our modules | Low–Medium | Keep our code in separate files; sync upstream monthly |
| Things AppleScript slow on big Today lists | Low | Cache + 60 s refresh |
| Focus Guard feels naggy and gets switched off | Medium | Escalate once, then go silent; easy snooze; tune threshold after week 1 |
| Mic-in-use signal false positives (e.g. dictation) | Medium (inference) | Only counts if mic in use > 2 min; tune after week 1 |

## 10. Confirmed decisions

1. Spotify Premium: **yes**.
2. Google calendar is in macOS Calendar: **yes**.
3. Granola default, Wispr Flow alternative — both installed: **yes**.
4. Pomodoro: profiles first (25/5, 50/10), then category.
5. Focus Guard and Privacy/Quiet added to v1 (M6).
6. Files tray with Downloads + Google Drive added to v1 (M7).
7. Clipboard history as its own view (M8). Long lists scroll inside a fixed-height notch. *To confirm: Google Drive for desktop is installed.*
