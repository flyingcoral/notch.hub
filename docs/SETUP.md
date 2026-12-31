# Notch Hub: one-time setup on the Mac

Each section is needed once. Everything is entered in **Settings → Notch Hub** (open the notch, click the gear).

## Spotify (M2: heart, add to playlist, repeat-one)

Needs Spotify Premium (Spotify's rule for developer-mode apps since Feb 2026).

1. Go to [developer.spotify.com/dashboard](https://developer.spotify.com/dashboard) and log in with your Spotify account.
2. **Create app**. Name and description: anything (e.g. "Notch Hub"). Website: leave blank.
3. **Redirect URI**: add exactly `notchhub://spotify-callback`.
4. Under "Which API/SDKs are you planning to use?" tick **Web API**. Save.
5. Open the app's **Settings** and copy the **Client ID** (not the secret; we don't use it).
6. In Notch Hub: Settings → Notch Hub → paste the Client ID → **Connect Spotify** → approve in the login sheet.
7. Open the notch → **Music** tab → pin up to 3 playlists (📌). They appear as one-tap buttons on Home.

The login refresh token is kept in the macOS Keychain (item "com.flyingcoral.notchhub"). **Disconnect** removes it.

## Things 3 (M3: Today list)

Nothing to enter. The first time the notch reads Things, macOS asks "Notch Hub wants to control Things3": click **OK**. If you clicked Don't Allow, fix it in System Settings → Privacy & Security → Automation → Notch Hub → Things3.

- Tick a task: it greys out and completes in Things after 5 s. Tick again within 5 s to undo.
- Right-click a task: ▶ Focus, Show in Things, add/remove tags.
- `+` opens Things' own Quick Entry (adds to Inbox).

## Notion Focus Log (M4: focus sessions)

1. Make the database: a full-page Notion database named **Focus Log** with these columns (exact names): `Title` (title), `Profile` (select), `Category` (select), `Date` (date), `Planned min` (number), `Actual min` (number), `Outcome` (select), `Notes` (text), `Things task` (URL). Missing columns are skipped, not an error.
2. Go to [notion.so/profile/integrations](https://www.notion.so/profile/integrations) → **New integration** → type Internal, pick your workspace → copy the token.
3. Open the Focus Log database → `•••` → **Connections** → add your integration.
4. In Notch Hub: Settings → Notch Hub → paste the token → **Save**, paste the database link → **Test connection**.

Sessions finished while offline (or before setup) wait in a queue and sync on the next success.

## Shortcuts

- `⌥⌘F` start / pause focus (change it in Settings → Notch Hub → Focus).

## Calendar (M5: next meeting, Join)

- The first time, macOS asks for Calendar access: click **Allow Full Access**. Your Google calendar must be added in the Calendar app (System Settings → Internet Accounts).
- Settings → Notch Hub → Meetings: choose **Granola** or **Wispr Flow** for Join + Notes, and which event titles to ignore (default `Focus, Hold`).
- The closed notch shows `Meet in Xm` from 10 minutes before; the icon pulses from 5 minutes.

## Guard & Privacy (M6)

All on by default; switch in Settings → Notch Hub → Guard & Privacy.

- **Focus Guard**: after 5 min of keyboard/mouse use with no focus session and no meeting, the closed notch shows `Focus?` and Home offers `25/5 · 50/10 · Not now`. At 15 min you get one macOS notification (allow notifications when asked), then it stays quiet until your next stretch of work. Pause it from the menu-bar icon (1h or until tomorrow).
- **Stealth**: the closed notch shows a note icon and bars instead of album art, and no song-title pop-ups.
- **Meeting mode**: during a calendar event with other people, or while the camera is on, the closed notch goes black and hover doesn't open it. `⇧⌘I` still opens it.
- **Quiet 1h** (`⌥⌘H`, the moon button, or the menu-bar icon): hides the notch and pauses Focus Guard for an hour. It leaves your Focus settings alone. Optional, if you also want it to turn on Do Not Disturb: make a Shortcut once and tick "Quiet also runs the Shortcut" in settings:
  1. Open **Shortcuts** → `+` → name it exactly **Notch Quiet**.
  2. Add **Adjust Date**: Add `1` `hours` to `Current Date`.
  3. Add **Set Focus**: Turn `Do Not Disturb` `On` until `Time` → pick **Adjusted Date**.
  4. Optional, to end early: a second shortcut **Notch Quiet Off** with **Set Focus**: Turn `Do Not Disturb` `Off`, then tick "Ending Quiet early runs…" in settings.

## Tray (M7)

- **Recent downloads** shows your last 10 files and updates live. No setup.
- **Google Drive**: needs Google Drive for desktop. In the Tray tab click **Pick folder…** and choose a folder under `CloudStorage → GoogleDrive-…` (one time; Notch Hub keeps the permission).
- Drag a row out into Slack, Mail, WhatsApp or a browser upload. Right-click: Open, Quick Look, Copy, Reveal in Finder, Share… (AirDrop, Messages, Mail), Park on Shelf.

## Clipboard (M8)

- `⌥⌘V` opens the Clipboard tab with search focused: type to filter, `↑`/`↓` to move, `↵` to copy back, `esc` to hand the keyboard back.
- Click any item to copy it. Pin keeps it forever. Filter by Text / Link / Image / File.
- Settings → Notch Hub → Clipboard: retention (200 items, 30 days), apps never to record (e.g. your banking app's bundle ID), and optional **Paste into the app I was in** (asks for Accessibility).
- Password-manager items marked "concealed" are skipped. Check once with yours: copy a password, it should not appear.

## Claude notifications

Settings → Notch Hub → Claude.

- **Local Claude Code sessions** (terminal, or the desktop app on Local): press **Add hooks**. It adds http hooks (Stop, Notification, PermissionRequest) to `~/.claude/settings.json`, pointing at `http://127.0.0.1:47821/notchhub/claude`, and keeps a backup at `~/.claude/settings.json.notchhub-backup`. The hooks also send which app/terminal tab the session runs in (env vars as headers), so Open can jump back. Restart running sessions. Builds with older hooks refresh them on launch.
- **Answer from the notch**: Allow/Deny a permission (90 s, then Claude asks itself), pick an answer to Claude's question, approve a plan or type what to change (5 min). Not held while a terminal or the Claude app is in front.
- **Open**: iTerm jumps to the exact tab (macOS asks once to let Notch Hub control iTerm). Other terminals and the Claude app are brought forward; the Claude app has no link to an existing session.
- **Cloud sessions and projects** (off by default): needs Full Disk Access, which current macOS only grants for the whole disk ("Bypass System Protections"). Untested. Items can be opened, not answered.
- **Focus**: during a focus block's work phase, the closed notch shows only a dim ✦ count. "Shows in focus" on a row (or the toggles in Settings) lets a project through.
