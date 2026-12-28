# morrowdash_min

> **MorrowDash — Minimal Variant**

> **Ethos: Simplicity, Calm & Effortless Readability** — *Zero visual clutter, crisp typography, quiet focus, and ultra-low battery draw.*

**morrowdash_min** *(MorrowDash Minimal)* is the calm, refined edition of the pitch-dark macOS desktop widget suite built in native Swift + AppKit. While its sibling [**morrowdash_max**](https://github.com/morrowww/morrowdash_max) embraces dense airplane-cockpit instrumentation and CRT scanlines, **morrowdash_min** *(MorrowDash Minimal)* follows a deliberately **minimalist ethos**: borderless cards, generous breathing room, scannable SF Pro typography, dates-with-events-only calendar layout, quiet single-line footers, a 1-keystroke low-brightness monochrome mode (**`⌥ E`**), and a smooth 3D domino-wave desktop flip (**`⌥ W`**) whenever you want an empty desktop.

<p align="center">
  <img src="assets/morrowdash-min-desktop.png" alt="morrowdash_min Desktop Preview" width="1000" />
</p>

---

## MorrowDash: Two Variants, Two Distinct Ethos

| Edition | Design Ethos | Best For |
| :--- | :--- | :--- |
| **[morrowdash_min](https://github.com/morrowww/morrowdash_min)** *(this repo)* | **Simplicity & Clarity** — Borderless typography, calm whitespace, dates-with-events Proton calendar, quiet 1-line summaries, monochrome calm mode (`⌥E`), battery-optimized | Everyday calm focus, instant legibility, and long unplugged laptop sessions |
| **[morrowdash_max](https://github.com/morrowww/morrowdash_max)** | **Detail & Instrumentation (Airplane Dashboard)** — CRT scanlines, bordered telemetry cards, 20-segment charge bars, full wattage/thermal/sunrise/sunset instrumentation | Tactical cockpit feel with every system metric visible at a glance |
| **[morrowdash_linux](https://github.com/morrowww/morrowdash_linux)** | **Fedora KDE Plasma Native** — Fully automated Linux edition (Antigravity + Calendar + Weather, every window freely movable & resizable) | Fedora KDE Plasma desktops (Wayland & X11) |
| **[betterprotoncalwidget](https://github.com/morrowww/betterprotoncalwidget)** | **iOS Native Scriptable Widget** — Zero-WebView, Lockdown-Mode-safe iPhone widget with travel timezone shifting | Matching iPhone Home Screen calendar |

---

## Widget Showcase

<p align="center">
  <img src="assets/morrowdash-min-music.png" alt="YouTube Music + Rolling Notepad Widget" width="690" />
</p>

<p align="center">
  <img src="assets/morrowdash-min-calendar.png" alt="Minimal Proton Calendar Widget" width="270" />
  &nbsp;&nbsp;
  <img src="assets/morrowdash-min-battery.png" alt="Minimal Batteries Widget" width="270" />
  &nbsp;&nbsp;
  <img src="assets/morrowdash-min-weather.png" alt="Minimal Weather Widget" width="270" />
</p>

### Suite Components

1. **Antigravity Widget (`antigravity-widget/`)** — Dual-model AI desktop workspace with:
   - **Top CLI-style prompt bar** directly beneath the ASCII portrait (`Enter` = newline, `Shift+Enter` = send; full click/select/undo editing; expands over chat while typing long prompts).
   - **Live Route Blueprint** beside the ASCII portrait + **maximum-verbosity live thinking trace** underneath your question while working (automatically collapses cleanly once the reply lands).
   - **Cyberpunk glitch-morph (`⌥ Q`)**: Synchronized 60fps GPU scanline glitch + ASCII character morph between **Antigravity** and **Gemini**.
   - **3-mode portrait click cycle**: **`RUNNING`** → **`WALKING`** → **`STILL`** (0-wakeup `select()` pipe) + 15-minute idle auto-freeze + full zero-CPU sleep when flipped via `⌥ W`.
2. **YouTube Music + Rolling Notepad (`youtube-music-widget/`)** — Wide `690 × 451 px` desktop music deck sitting above Calendar & Weather ([module README](youtube-music-widget/README.md)):
   - **Sign-in activation**: Ships completely logged out — click **`Sign in`** inside the widget to connect your own YouTube Music account and sync your live 2-row **`Listen again`** carousel and **`Quick picks`**.
   - **Full Songs + Videos search & auto-expanding `Up Next` radio**: Always-open top-left search bar; **Up Next** stays hidden while idle so `Listen again` spans the full width, and appears automatically once a track plays.
   - **Audio-only enforcement & fast switching**: Hides `<video>` from GPU compositing, prefers YouTube Music's native Song mode, clamps video-only uploads to `144p` (keeping full-quality Opus/AAC audio), and switches tracks in ~0.6 s via `#movie_player.loadVideoById()`.
   - **Rolling Notepad (`⌥ A`)**: Smooth 3D-flip back face where pressing **`Enter`** rolls notes down with timestamps to reveal fresh space at the top (auto-saved locally at `~/.config/agy-assistant/rolling_notes.json`, `chmod 600`); music keeps playing uninterrupted.
   - **Smart `⌥ W` sleep**: Keeps music playing if active when flipped hidden; unloads completely to `0%` CPU if idle or paused.
3. **Minimal Calendar Widget (`calendar-widget/`)** — Condensed 7-day read-only Proton Calendar ICS agenda (`340 × 430 px`) showing **only dates with events** with crisp day dividers:
   - Multi-day / all-day stays rendered as tinted pills; single-line timed events with dots and timestamps.
   - **Automatic travel timezone shifting**: Adjusts automatically to your Mac's current timezone and shows an amber original-timezone note *only* when an event's Proton timezone differs from your laptop's timezone.
   - **Click any event** → centered detail popup with full schedule, notes, and **`Open in Google Maps ↗`** (diacritic-normalized `?q=` search opening real place cards + red pins in Firefox).
   - **Privacy-first**: Your Proton `.ics` link is stored locally in `~/.config/calendar-widget/feeds.json` (`chmod 600`) and is **never** stored in the repository.
4. **Minimal Batteries Widget (`battery-widget/`)** — Compact bottom-right vertical strip (`172 px`) monitoring `MacBook`, `AirPods Pro` L/R/Case, and `iPhone` with thin circular rings, drag-to-reorder, throttled IOKit/Bluetooth polling, and full `⌥ W` deep sleep.
5. **Minimal Weather Widget (`weather-widget/`)** — Tight `340 × 430 px` 7-day Morning / Afternoon / Evening forecast with clickable city search (Open-Meteo, zero GPS), daily max UV, and full `⌥ W` deep sleep.
6. **Matrix Dock (`matrix-dock/`)** — Pitch-dark bottom panel featuring Spotlight search (apps, `mdfind` files, System Settings, calculator), live red notification badges (`AXStatusLabel` + throttled `lsappinfo`), zero-subprocess CoreAudio volume, hidden-app rules, and a single coalesced `4.0 s` timer.

---

## Global Suite Shortcuts

| Shortcut | Action |
| :--- | :--- |
| **`⌥ W`** | VSync-locked 3D **domino-wave flip** putting all 5 desktop widgets into deep `0%` CPU sleep *(music keeps playing if active; Matrix Dock stays)* |
| **`⌥ A`** | 3D-flip the YouTube Music widget to reveal the **Rolling Notepad** (and back — music keeps playing uninterrupted) |
| **`⌥ Q`** | **Glitch-morph** between Antigravity and Gemini CLI |
| **`⌥ E`** | Toggle **Calm Monochrome Mode** (low-brightness black & white across all 5 widgets) |
| **`⌥ Space`** | Float Antigravity Widget on top / pin back to desktop |
| **`Shift + Enter`** | Send prompt (`Enter` inserts a new line) |

---

## Prerequisites & Installation

- **macOS 14+** + Xcode Command Line Tools (`xcode-select --install`)
- For Antigravity Widget: `brew install tmux node` and [Antigravity CLI](https://antigravity.google) (`agy`)

```bash
git clone https://github.com/morrowww/morrowdash_min.git
cd morrowdash_min
./install.sh
```

> **Proton Calendar Setup:** `./install.sh` will prompt you to paste your secret Proton Calendar `.ics` link (or right-click the Calendar widget → **Manage Proton ICS Feeds…** anytime). Your link is saved strictly locally at `~/.config/calendar-widget/feeds.json` (`chmod 600`).

---

## Uninstalling

```bash
./uninstall.sh
```

## License

[MIT](LICENSE)
