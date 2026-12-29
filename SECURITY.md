# Security

## Reporting a problem

Please report security problems privately through GitHub: the repo's **Security** tab, then **Report a vulnerability**. Do not open a public issue for them.

## What the app can reach

| Access | Why | Where it goes |
|---|---|---|
| Calendars (asks first) | Show your next events | Stays on the Mac |
| Automation for Spotify / Music (asks first) | Show and control the song | Stays on the Mac |
| Battery, CPU, memory, disk, network counters | System tab and speed meter | Stays on the Mac |
| Internet on/off, sound output device name, plugged-in drive name | Alerts | Stays on the Mac |
| `geocoding-api.open-meteo.com`, `api.open-meteo.com` | Weather | Only the city name you set |
| `*.scdn.co`, `*.spotifycdn.com` | Spotify cover art | Only the cover link Spotify gives |

No account, no analytics, no ads, no tracking. Settings are kept in the app's own preferences on the Mac.

## How it is built

- Hardened runtime, with only the Apple Events and Calendars entitlements.
- All network calls are HTTPS, with 15 second timeouts, a size limit, no cookies and no cache on disk.
- AppleScript is run through the system's `osascript` with fixed scripts; outside text such as song names is never put into a script. A script that hangs is stopped after 5 seconds.
- Releases are built by GitHub Actions from the tagged source, with a SHA-256 checksum next to the zip.
- Release builds are signed ad hoc, not with an Apple Developer ID, and are not notarized yet. Check the checksum before opening a download.
