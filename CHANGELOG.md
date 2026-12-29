# Changelog

## 1.2.0

- More alerts in the notch: a new song (with its cover), internet lost or back, AirPods / headphones / speakers switching, a drive plugged in or removed, and the disk almost full.
- New alert animation: the island springs open with a glow in the alert's colour, the icon pops in with a ripple, the words slide in one after another, and a coloured line runs out the time.
- Alerts now wait their turn instead of cutting each other off.
- Settings: turn each kind of alert on or off.

## 1.1.0

- App icon: the black island growing out of the notch, with a cover, music bars and a progress line.
- New look from the design board: a tab bar beside the notch (Music, Calendar, Weather, System, Timer), opening on whatever matters now.
- Weather shows the next 8 hours. System shows rings for CPU, memory, disk and battery, plus a live network chart.
- Network speed meter: choose "Network speed" in Settings and the closed island shows live download and upload beside the notch when nothing else is going on.
- Timer: 5, 15 and 25 minute presets with a ring, pause, resume and reset.
- Alerts grow out of the notch for 4 seconds with a line showing the time left.
- Settings: music app choice, hover delay, alerts on or off, °C or °F, and a privacy note.
- Menu bar: start a 25 minute timer and play or pause music.
- Security: hardened runtime with only two entitlements; HTTPS only with timeouts, a size cap and no cookies or cache; Spotify covers only from Spotify's image hosts; AppleScript calls time out after 5 seconds; temporary cover files get a random name and are deleted at once.
- New bundle ID `io.github.asifur94.notchboard`, so macOS asks once more for Calendar and Automation access.
- Universal build (Apple silicon and Intel) and GitHub Releases from a version tag.

## 1.0

- First version: music, calendar, weather, system, timer and alerts in the notch.
