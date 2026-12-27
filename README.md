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
   - **3-mode portrait click cycle**: **`RUNNING`** (10 FPS) → **`WALKING`** (eco) → **`STILL`** (0% CPU) + 15-minute idle auto-freeze.
   - **Battery-optimized**: Throttled idle sync, zero-parse fast-path when unchanged, 60Hz PTY batching, and automatic display-sleep pause.
2. **Minimal Calendar Widget (`calendar-widget/`)** — Read-only Proton Calendar ICS agenda showing **only dates with events** across a 45-day horizon:
   - Multi-day / all-day stays rendered as tinted pills; timed events with crisp dots.
   - **Automatic travel timezone shifting**: Adjusts automatically to your Mac's current timezone and shows an amber original-timezone note *only* when an event's Proton timezone differs from your laptop's timezone.
   - **Click any event** → centered detail popup with full schedule, notes, and **`Open in Google Maps ↗`** (drops a direct location pin).
   - **Privacy-first**: Your Proton `.ics` link is stored locally in `~/.config/calendar-widget/feeds.json` (`chmod 600`) and is **never** stored in the repository.
3. **Minimal Batteries Widget (`battery-widget/`)** — Borderless pitch-dark battery monitor (`MacBook`, `AirPods Pro` L/R/Case, `iPhone`) with thin circular rings, big clean percentages, drag-to-reorder, instant IOKit hardware notifications, and a quiet 1-line health/draw footer.
4. **Minimal Weather Widget (`weather-widget/`)** — Clean `40px` current temp, clickable city search (Open-Meteo geocoding, zero GPS), borderless 7-day Morning / Afternoon / Evening forecast with whole-row snap scrolling, and a quiet 1-line summary (`Feels · Wind · Humid · daily max UV`).
5. **Matrix Dock (`matrix-dock/`)** — Pitch-dark bottom panel featuring:
   - **Spotlight-style launcher**: Searches all apps, Desktop/Documents/Downloads/iCloud files (`mdfind`), System Settings panes, and instant math calculations (`↑`/`↓`/`Enter`/`Esc`).
   - **Live red notification badges** (`AXStatusLabel` + `lsappinfo` fallback) for WhatsApp, Messages, Mail, etc.
   - **Zero-subprocess CoreAudio volume**, minute-accurate clock redraws, and display-sleep timer pause (`~0.1%` idle CPU).

---

## Global Suite Shortcuts

| Shortcut | Action |
| :--- | :--- |
| **`⌥ W`** | VSync-locked 3D **domino-wave flip** hiding/revealing all 4 desktop widgets to reveal an empty desktop *(Matrix Dock stays)* |
| **`⌥ Q`** | **Glitch-morph** between Antigravity and Gemini CLI |
| **`⌥ E`** | Toggle **Calm Monochrome Mode** (low-brightness black & white across all 4 widgets) |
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
