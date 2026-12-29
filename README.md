<img src="design/icon/icon-1024.png" width="128" alt="NotchBoard icon">

# NotchBoard

A native macOS app that turns the MacBook notch into a live island, like Dynamic Island. Music, calendar, weather, system stats, a timer and alerts, right where the camera is. Needs macOS 13 or later. Works on Macs without a notch too, as a slim bar at the top of the screen.

![Design board](design/notchboard-design-board.png)

## Install

**From Releases:** download the latest `NotchBoard-vX.Y.Z.zip` from the [Releases page](../../releases), unzip it and move NotchBoard to Applications. The app is not notarized by Apple yet, so the first time right-click it and choose **Open**. Check the download with the `.sha256` file next to it:

    shasum -a 256 -c NotchBoard-vX.Y.Z.zip.sha256

**From source:** on the Mac, run

    bash install.sh

This builds the app, puts it in Applications and opens it. Apple's Command Line Tools are needed; the script opens their installer if they are missing.

## Use

- Closed, the island shows one thing beside the camera, in this order: a running timer, an event in the next 10 minutes, the song playing, then weather and battery (or a live network speed meter, picked in Settings).
- Move the pointer onto the notch to open it. Tabs: Music, Calendar, Weather, System, Timer.
- Alerts pop out of the notch for 4 seconds with a springy animation: charger in or out, battery at 20%, an event about to start, a finished timer, a new song, internet lost or back, AirPods or speakers switching, a drive plugged in, and the disk almost full. Each kind can be turned off in Settings.
- Notifications from other apps (Mail, WhatsApp and so on) stay in Notification Centre: macOS does not let ordinary apps read them.
- The capsule icon in the menu bar has Settings, a 25 minute timer, play/pause and Quit.

The first time, macOS asks for Calendar access and for permission to control Spotify or Music. Allow them for those tabs to work. Video in a browser is not shown, since macOS does not share that with ordinary apps.

## Privacy

Everything stays on the Mac except two things: the city name is sent to [Open-Meteo](https://open-meteo.com) for the weather, and Spotify cover images are loaded from Spotify. No account, analytics or tracking. See [SECURITY.md](SECURITY.md).

## Remove

Turn off "Open at login" in Settings, quit from the menu bar, then delete NotchBoard from Applications.

## Make a release

1. Put the new number in `VERSION` and add it to `CHANGELOG.md`.
2. Commit, then tag and push: `git tag v1.1.0 && git push origin v1.1.0`
3. GitHub Actions builds the universal app and publishes it on Releases with a checksum.

## Project

- `Sources/`: the Swift app (SwiftUI + AppKit)
- `scripts/build.sh`: builds `build/NotchBoard.app` (`--universal` for Apple silicon + Intel)
- `install.sh`: build and install on this Mac
- `design/`: the design board and one image per state (`board.html` is the source)
- `design/icon/`: the app icon (`icon.html` is the source, `icon-1024.png` the master)
- `Resources/AppIcon.icns`: the icon built into the app
- `.github/workflows/`: build check on every push, release on every version tag
