# YouTube Music + Rolling Notepad Widget (`youtube-music-widget/`)

Pitch-dark standalone **YouTube Music desktop player** with a 3D-flippable **Rolling Notepad (`⌥ A`)**, built in native Swift + AppKit + WebKit for **morrowdash_min**.

<p align="center">
  <img src="../assets/morrowdash-min-music.png" alt="YouTube Music Widget Preview" width="690" />
</p>

## Features

- **Account Sign-In Required for Sync**: Ships completely logged out — click **`Sign in`** inside the widget (or right-click → **Sign in to YouTube Music…**) to sign into your own Google / YouTube Music account in a persistent WebKit window.
- **2-Row `Listen again` + `Quick picks`**: Syncs directly from your signed-in YouTube Music Home (`FEmusic_home`) with circular artist portraits, 16:9 video cards, and square album covers.
- **Full Songs & Videos Search**: Always-open top-left search bar returns Top Results, Songs, and Videos matching `music.youtube.com`.
- **Audio-Only Enforcement**: Never renders video frames on the GPU; prefers YouTube Music's native **Song** mode and clamps video-only uploads to `144p` while streaming full-quality Opus/AAC audio.
- **Instant Track Switching (~0.6 s)**: Reuses `#movie_player.loadVideoById()` with zero page reloads after initial warmup, plus an auto-expanding **Up Next** radio rail (hidden when idle so `Listen again` spans the full width).
- **Rolling Notepad (`⌥ A`)**: Press **`⌥ A`** anywhere to smoothly 3D-flip the widget to a local rolling notepad (`Enter` rolls notes down with timestamps, `Shift+Enter` adds a new line, click any old note to edit inline, auto-saved locally to `~/.config/agy-assistant/rolling_notes.json` with `chmod 600`). Music keeps playing uninterrupted while taking notes.
- **Smart `⌥ W` Deep Sleep**: If music is playing when flipped hidden, audio continues seamlessly while the UI sleeps; if paused or idle, the player unloads completely (`0%` CPU).

## Standalone Build

```bash
./build.sh
open ~/Applications/NowPlayingWidget.app
```
