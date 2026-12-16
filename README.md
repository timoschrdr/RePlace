<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/icon-dark.png">
    <img src="docs/icon-light.png" width="128" alt="RePlace. app icon">
  </picture>
</p>

# RePlace.

A small macOS app that sets a simulated GPS location, or a moving route, on your iPhone. Pick a place on the map, search an address or paste coordinates. It works for the whole device, so every app sees it. Available in English and German.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshot-point-dark.jpg">
    <img src="docs/screenshot-point-light.jpg" width="32%" alt="Point mode: the Golden Gate Bridge is set as the simulated location, with coordinates and favorites in the floating sidebar">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshot-route-dark.jpg">
    <img src="docs/screenshot-route-light.jpg" width="32%" alt="Route mode: a planned route through Berlin with three waypoints, speed, length, start and estimated end time">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshot-running-dark.jpg">
    <img src="docs/screenshot-running-light.jpg" width="32%" alt="A running route: the map follows the simulated location and shows the current speed and the progress">
  </picture>
</p>

## Download

Get the latest build from the [Releases page](https://github.com/timoschrdr/RePlace/releases/latest) (Apple silicon, macOS 27). The app is not notarized, so macOS blocks it on the first launch: open **System Settings → Privacy & Security** and click **Open Anyway**, or run `xattr -dr com.apple.quarantine /Applications/RePlace..app` once. Or build it yourself (below).

## Requirements

- macOS 27 and Xcode (RePlace. uses Apple's `devicectl`, the tool behind Xcode's "Simulate Location"; no jailbreak, no third-party tools)
- An iPhone that is connected (for routes best with a cable, because Wi-Fi can stall), unlocked and paired, with **Developer Mode** turned on (Settings → Privacy & Security)

## Build

Open `RePlace.xcodeproj` in Xcode, choose **My Mac** and press ⌘R. It is signed locally, so no Apple Developer account is needed. To ship your own build, change the bundle identifier (`de.timoschroeder.RePlace`).

## Usage

**Point:** choose your iPhone (a small symbol shows whether it is connected by cable or over the network), search an address (suggestions appear while you type), click the map or enter `latitude, longitude` (decimal commas work too), then press **Set Location**. The sidebar shows when it was set. **Reset** brings back the real location; the simulation also ends when the connection is lost. If the iPhone disconnects while a simulation is active, RePlace. shows a notification (not for drops that are over within 10 seconds, and not again after two within 10 minutes). It stays on the iPhone if you just quit the app, so RePlace. tells you at the next start; **Settings** can reset it for you when you quit.

**Where is the iPhone?** A dot on the map shows the current position: red where RePlace. put the iPhone, blue for the real location after **Reset**. `devicectl` cannot read the iPhone's own position, so the blue dot is the location of your Mac (macOS asks for permission once). It is only displayed: **Reset** just ends the simulation and sends no position to the iPhone.

**Favorites:** the plus button saves the current location and lets you name it right away; rename it later with the pencil that appears on hover, or by right-clicking.

**Sounds:** soft synth chords confirm when a location is set, reset or a route arrives, and the buttons, switches and zoom answer with wooden taps. Mute them with the speaker button on the map or in **Settings**.

**Route:** switch to **Route** and click the map (or pick a place) to add waypoints. Drag a pin to move it, undo with ⌥⌘Z. Choose a speed, then **Start Route**. The iPhone moves along the route and stops at the last waypoint. **Pause** and **Continue** work at any time, even with a different speed. The arrows next to the waypoints (or ⌥⌘R) **reverse the route**, so the iPhone takes the same way back. The map moves along until you move it yourself; the location button lets it follow again. The sidebar shows the estimated end time, which becomes the real arrival time. Routes can be saved, **imported and exported as GPX** (menu *Simulation*, or drop a `.gpx` file on the window). The route and its pins only show in route mode. Your waypoints and settings are remembered.

**Options** (folded away by default): **Follow roads** routes the whole trip from first to last waypoint with Apple Maps, so longer drives use the motorway, and waypoints only count where the route would otherwise miss them. **Motorways** (from 20 km/h) can be preferred, which takes a motorway route when one exists, even if a route through town is a little faster; or avoided. Avoiding is a request to Apple Maps, so a motorway may still be used when there is no reasonable other way. A route can only join a motorway at its ramps, so for short trips click near an on-ramp and an exit. With **Follow roads** off, the path is a straight line through your clicks.

**Motorway speed** sets a separate speed for motorways with its own slider under the speed (80 to 160 km/h); on all other roads the limit is then 70 km/h. Like the normal speed it can be changed while a route is paused. Motorways are recognized from the directions of Apple Maps, without extra requests. This works well where they have numbers such as A43 or M25. Motorways that only have a name may count as normal roads.

**Speed and direction:** during a route apps on the iPhone also see the current speed and the direction of travel, not only the position. A single location has no speed.

**Natural pace** varies the speed and stops briefly now and then, for example at crossings, but never on recognized motorways. The speed you set is the maximum. Apple Maps does not say where traffic lights are, so the stops are random. The estimated end time includes them.

**GPS inaccuracy** shifts the position by a few meters during a route, also while it stands still, like a real receiver. The end point and single locations stay exact.

**Shortcuts:** ⌘↩ main button, ⌘R reset, ⌥⌘Z undo, ⌘O import GPX, ⌘E export, ⌃⌘F full screen. The buttons on the map switch between map and satellite, show the current location, mute the sounds, show the whole route and (bottom right) zoom. **Settings** (⌘,) lets you pick another app icon for the Dock and show the current simulated speed on the map.

## Tests

`⌘U` in Xcode runs the unit tests (coordinates, route geometry, speed schedule, speed scale, GPX, error messages and the model; no iPhone or network needed).

## Releases

Run `scripts/create-signing-identity.sh` once, then `scripts/release.sh` for every release; it writes a ZIP file to `release/`. The app is signed with a self-signed certificate that stays the same, so macOS can keep permissions such as the location access after an update. The private key stays in your keychain and must never be committed. Signing this way does not replace notarization.

## Privacy

RePlace. collects nothing and has no accounts, analytics or tracking. The map, address search and road routing come from Apple Maps, so search text and, with **Follow roads** on, waypoint coordinates are sent to Apple ([privacy policy](https://www.apple.com/legal/privacy/)). Coordinates reach only the iPhone you select, through `devicectl`. The Mac's location is used only to draw the marker; it is not saved or sent to the iPhone. Favorites, saved routes, your last waypoints and settings, the chosen icon and the position and time of the last simulation are stored locally in the app's preferences.

## Responsible use

Use RePlace. only on your own devices, for development, testing and privacy purposes. Many apps and services forbid faking your location and may suspend accounts that do so. You are responsible for how you use it. The software is provided as is, without warranty.

## Credits

The raccoon artwork was generated with ChatGPT (OpenAI) and then cut out and cropped. The pin icon and the rest were created for this project.

## License

MIT, see [LICENSE](LICENSE). Security issues: see [SECURITY.md](SECURITY.md).
