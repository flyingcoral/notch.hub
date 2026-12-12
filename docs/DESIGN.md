# Notch Hub: design notes

**Clickable mockup:** [Notch Hub v1 mockup](https://claude.ai/artifact/7FtkB41CNCn5Vc8Fd5sr57) (Home, Music, Today, Focus, Calendar, Tray, Clipboard). Sample data only.

Design reference for interaction patterns: NotchNook. We borrow layout ideas, not its code, art or branding.

## Structure

- **Closed notch:** shows one thing, in priority order: running focus timer → meeting within 10 min → Spotify playing → nothing. Never shows song, task or meeting titles while closed (Stealth).
- **Expanded (hover):** Home = one row of four panes (Music · Focus · Today · Next meeting) with thin dividers.
- **Pill nav** under the notch: Home · Music · Today · Focus · Calendar · Tray · Clipboard.
- **Fixed height, scroll inside.** The expanded notch never grows; long lists scroll within their column.

## Tokens

| Token | Value | Use |
|---|---|---|
| Panel | `#000`, bottom corner radius 34 | Notch body |
| Surface 1 / 2 / 3 | `#111` / `#1C1C1E` / `#2C2C2E` | Cards, buttons, selected rows |
| Text primary / secondary / tertiary | `#FFFFFF` / `#C7C7CC` / `#8E8E93` | — |
| Divider | `#262626`, 1 pt | Between panes |
| Meetings / links | `#0A84FF` | Join, next-meeting label, today in week strip |
| Music actions | `#1DB954` | Liked, repeat on, added to playlist |
| Destructive / calendar header | `#FF453A` | Stop early, delete, date header |
| Pinned | `#FFD60A` | Clipboard pins |

**Focus categories** (timer and progress take the category colour):

| Category | Colour |
|---|---|
| Deep Work | `#FF9F0A` |
| Prep | `#64D2FF` |
| Admin | `#BF5AF2` |
| Learning | `#30D158` |
| Personal | `#FF375F` |

**Type:** SF Pro (system). Timer uses tabular (monospaced) digits: 64 pt on Home, 104 pt in Focus view. Section titles 15–16 pt semibold; rows 14–15 pt; meta 11–12 pt.

**Shapes:** pills and buttons have radius = height ÷ 2. Rows 42–44 pt tall. Touch/click targets at least 28 pt.

## Shortcuts

| Shortcut | Action |
|---|---|
| `⌥⌘N` | Toggle expanded notch |
| `⌥⌘F` | Start / pause focus |
| `⌥⌘V` | Open Clipboard |
| `⌥⌘H` | Quiet 1h |
