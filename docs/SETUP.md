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
