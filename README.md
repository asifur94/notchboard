# NotchBoard

A native macOS app (Swift, macOS 13+) that turns the MacBook notch into a live island, like Dynamic Island: music, calendar, weather, system stats, a timer and live alerts.

## Design (v1)

- `design/notchboard-design-board.png`: every state on one board
- `design/screens/` (2x Retina):
  1. `01-collapsed-states.png`: what rests beside the camera (timer › event soon › music › weather + battery)
  2. `02-music.png`: hover, Spotify / Apple Music controls
  3. `03-calendar.png`: hover, next 3 events today and tomorrow
  4. `04-weather.png`: hover, now plus the next hours, city from the time zone
  5. `05-system.png`: hover, CPU, memory, disk, network speed, battery
  6. `06-timer.png`: hover, 5 / 15 / 25 minute presets
  7. `07-alerts.png`: charger, battery 20%, event soon, timer done (4-second pop-out)
  8. `08-settings.png`: menu bar capsule menu and the Settings window
  9. `09-no-notch-mac.png`: slim top bar on Macs without a notch
- `design/board.html`: the source. Open `board.html#s2` to see one state on its own.

The song, events, city and numbers in the mockups are example content.
