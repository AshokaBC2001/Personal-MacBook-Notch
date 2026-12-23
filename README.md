<p align="center">
  <img src="Resources/AppIcon.png" width="128" alt="Personal Notch icon">
</p>

<h1 align="center">Personal Notch</h1>

<p align="center">
  A lightweight macOS app that turns your MacBook's notch into a hub for music, calendar, notes, files and clipboard history.<br>
  Hover the notch to open it. Move away to close it.
</p>

---

## Features

**Home**
- **Now Playing**: album art, title and artist, a draggable progress bar, and previous / play-pause / next. **Shuffle** and **repeat** (off, all, one song) appear when the player lets other apps control them. Works with Apple Music, Spotify and browsers. Click the artwork to open the player.
- **Calendar**: events for yesterday, today and tomorrow, coloured by calendar. A **Join** button appears on Zoom, Google Meet, Teams and Webex events from 10 minutes before they start.
- **App launcher**: a grid of your favourite apps. Add with **+**, right-click to reorder or remove.
- **Quick Notes**: click *"What's on your mind?"*, type, and press Enter. Tick notes off when they're done; right-click to copy one.

**Shelf**
- Drag files onto the notch, even while it's closed, to park them. Drag them out into any app later.
- **Screenshots** land here by themselves as you take them, newest first (the latest 10). Delete a screenshot in Finder and it leaves the Shelf too. Turn this off in the ⚙︎ menu.
- Quick Look thumbnails; right-click to open, show in Finder, copy the path or AirDrop.
- Only references to files are kept, never copies.

**Clipboard**
- The last 10 text items you copied, each kept for 30 minutes, shown as cards with a one-click copy button.
- Drag a card into any app to drop the text there.
- Pin items to keep them longer. History lives in memory only and is never written to disk.
- Copies from password managers are skipped automatically.

**Also**
- **Closed-notch activity**: while music plays, the notch widens slightly to show tiny album art and an animated waveform tinted to the artwork.
- **Keep Awake**: a ☕︎ toggle in the top bar stops your Mac from sleeping. A cup appears beside the closed notch while it's on. It always starts off.
- **Two themes**: solid **Black**, or see-through **Liquid Glass** like Control Center, in the same shape. Switch under **⚙︎ → Theme**.
- **Open at Login**: on by default when installed; toggle it from the ⚙︎ menu.
- No Dock icon and no menu bar icon: the app lives entirely in the notch.

## Lightweight by design

- About **15 MB** of memory and **0% CPU** when idle.
- **No polling** for hover, music or calendar: everything is driven by system events. The only regular work is a cheap clipboard check twice a second, which macOS requires because it has no clipboard-changed notification.
- The waveform is animated by Core Animation in the system's render server, not by the app.
- The calendar database is only opened after you grant access.

## Requirements

- **macOS 26 (Tahoe) or later**
- A MacBook with a notch. On other displays the app draws a notch-sized area at the top centre of the screen.
- **Xcode Command Line Tools** (Swift 6.2 or later). The full Xcode app is **not** required.

```bash
xcode-select --install
```

## Install

```bash
git clone https://github.com/AshokaBC2001/Personal-MacBook-Notch.git
cd Personal-MacBook-Notch
./install.sh
```

`install.sh` builds the app, copies it to `/Applications/Personal Notch.app`, removes the temporary build copy, and launches it. Run it again whenever you change the code.

To build without installing, run `./build.sh`. The app is written to `build/Personal Notch.app`.

### First run

1. Hover over the notch. The panel opens on the **Home** tab.
2. In the Calendar section, click **Allow Access** and approve the macOS prompt.
3. Allow access to the Desktop folder when macOS asks, so new screenshots can appear on the Shelf.
4. Play something in Music, Spotify or a browser to see Now Playing.

> The app is signed locally (ad hoc), not with an Apple Developer ID, so macOS may ask for Calendar and Desktop access again after you reinstall a rebuilt version.

## Using it

| Where | What |
|---|---|
| 🏠 **Home** tab | Now Playing · Calendar · App launcher · Quick Notes |
| 🗄 **Shelf** tab | Files you've parked. **AirDrop All** and **Clear** sit in the top bar. |
| 📋 **Clipboard** tab | Recent copies. **Clear** sits in the top bar. |
| ☕︎ (top bar) | Keep Awake on/off |
| ⚙︎ (top bar) | Pause clipboard history · Clear clipboard history · Theme · Add screenshots to Shelf · Open at Login · Quit |
| ✕ (top bar) | Close the panel |

## How Now Playing works

Since macOS 15.4, only Apple-signed processes may read the system's Now Playing information. Personal Notch ships a tiny helper library ([`Helper/NowPlayingHelper.m`](Helper/NowPlayingHelper.m)) that is loaded into macOS's built-in `/usr/bin/perl`, an Apple-signed host. The helper streams playback changes to the app as JSON lines and accepts play / pause / skip / seek commands. It is event-driven, uses about 4 MB, and exits when the app quits.

This relies on the private MediaRemote framework, the same approach other notch apps use, so a future macOS update could break it.

## Privacy

Everything stays on your Mac. The app makes **no network requests**.

| Data | Where it lives |
|---|---|
| Clipboard history | Memory only; cleared after 30 minutes, on quit, or on demand |
| Quick Notes, launcher apps, shelf file paths | The app's local preferences (`com.personal.notch`) |
| Screenshots | Stay where macOS saves them; the Shelf only keeps a reference |
| Calendar events | Read on demand through EventKit; never stored |

## Project structure

```
Sources/PersonalNotch/
  main.swift, AppDelegate.swift     App entry point and setup
  NotchController.swift             Notch window, hover/drag handling, expand/collapse, ⚙︎ menu
  NotchView.swift                   Notch shape, top bar, tabs, closed-notch activity
  Theme.swift                       Black and Liquid Glass themes
  NowPlayingService.swift           Talks to the Now Playing helper
  NowPlayingWidget.swift            Now Playing UI, progress bar, waveform
  CalendarService.swift             EventKit access and meeting-link detection
  CalendarWidget.swift              Calendar UI
  HomeWidgets.swift                 App launcher and Quick Notes UI
  LauncherStore.swift, NotesStore.swift
  ShelfStore.swift, ShelfPanel.swift
  ScreenshotWatcher.swift           Notices new screenshots for the Shelf
  ClipboardStore.swift, ClipboardPanel.swift
  KeepAwake.swift                   Power assertion for Keep Awake
  LoginItem.swift                   Open at Login
  ViewState.swift                   Build workaround (see below)
Helper/NowPlayingHelper.m           Now Playing helper, loaded into /usr/bin/perl
Tools/make_icon.swift               Draws the app icon
Resources/AppIcon.icns, .png        App icon
build.sh, install.sh                Build and install scripts
```

### Development notes

- **App icon**: the icon is drawn in code. Edit `Tools/make_icon.swift`, then run `swift Tools/make_icon.swift` to regenerate `Resources/AppIcon.icns`.
- **`@ViewState` instead of `@State`**: in the macOS 27 SDK, SwiftUI's `@State` is a macro whose plugin ships only with the full Xcode app. `ViewState.swift` aliases the classic property wrapper so the project builds with just the Command Line Tools.

## Uninstall

1. Click **⚙︎ → Quit Personal Notch**. Turn off **Open at Login** first if you like, or remove it in System Settings → General → Login Items.
2. Delete `/Applications/Personal Notch.app`.
3. Optionally remove saved notes and settings:
   ```bash
   defaults delete com.personal.notch
   ```

## License

Released under the [MIT License](LICENSE).
