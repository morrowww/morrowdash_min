#!/usr/bin/env python3
"""Animated truecolor ASCII assistant header for the dual-model Antigravity chat widget.
Cross-platform: Linux, macOS (Apple Silicon & Intel), and Windows."""

import getpass
import json
import math
import os
import platform
import random
import re
import select
import shutil
import signal
import subprocess
import sys
import textwrap
import time
from datetime import datetime

OS_NAME = platform.system()
IS_MAC = OS_NAME == "Darwin"
IS_WIN = OS_NAME == "Windows"

# Ensure UTF-8 box/rain glyphs work on Windows consoles and enable VT100 truecolor
if hasattr(sys.stdout, "reconfigure"):
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass

if IS_WIN:
    try:
        import ctypes
        kernel32 = ctypes.windll.kernel32
        handle = kernel32.GetStdHandle(-11)  # STD_OUTPUT_HANDLE
        mode = ctypes.c_uint32()
        if kernel32.GetConsoleMode(handle, ctypes.byref(mode)):
            kernel32.SetConsoleMode(handle, mode.value | 0x0004)  # ENABLE_VIRTUAL_TERMINAL_PROCESSING
    except Exception:
        pass

RESET = "\033[0m"
BG_BLACK = "\033[48;2;0;0;0m"
HIDE_CURSOR = "\033[?25l"
SHOW_CURSOR = "\033[?25h"
ALT_ON = "\033[?1049h"
ALT_OFF = "\033[?1049l"
CLEAR = "\033[2J\033[H"


def fg(r, g, b):
    return f"\033[38;2;{r};{g};{b}m"


def goto(row, col=1):
    return f"\033[{row};{col}H"


C_CYAN = fg(0, 238, 255)
C_CYAN_DIM = fg(0, 108, 130)
C_CYAN_SOFT = fg(145, 248, 255)
C_MAGENTA = fg(255, 58, 168)
C_GREEN = fg(0, 255, 130)
C_WHITE = fg(235, 253, 255)
C_SLATE = fg(98, 132, 140)
C_RAIN = fg(16, 76, 94)
C_RAIN_BRIGHT = fg(85, 222, 245)

BAR_CHARS = " ▁▂▃▄▅▆▇█"
CONFIG_DIR = os.path.expanduser("~/.config/agy-assistant")
PORTRAIT_GEMINI_PATH = os.path.join(CONFIG_DIR, "portrait.json")
PORTRAIT_AGY_PATH = os.path.join(CONFIG_DIR, "portrait-agy.json")
MODE_PATH = os.path.join(CONFIG_DIR, "mode")
ANIM_STATE_PATH = os.path.join(CONFIG_DIR, "anim_state")
LAST_ACTIVITY_PATH = os.path.join(CONFIG_DIR, "last_activity")
ANIM_PID_PATH = os.path.join(CONFIG_DIR, "anim.pid")
LIVE_STATUS_PATH = os.path.join(CONFIG_DIR, "live_status.json")
FLIP_SLEEP_PATH = os.path.join(CONFIG_DIR, "flip_sleep")
IDLE_FREEZE_SECONDS = 15 * 60  # 15 minutes of inactivity auto-freezes portrait
running = True
wake_requested = False

# Non-blocking self-pipe for true 0-wakeup interruptible sleep via select()
_WAKE_R, _WAKE_W = os.pipe()
os.set_blocking(_WAKE_R, False)
os.set_blocking(_WAKE_W, False)


def _signal_pipe():
    try:
        os.write(_WAKE_W, b"1")
    except OSError:
        pass


def _stop(_sig, _frame):
    global running
    running = False
    _signal_pipe()


def _wake(_sig, _frame):
    global wake_requested
    wake_requested = True
    _signal_pipe()


def is_flip_sleeping():
    try:
        with open(FLIP_SLEEP_PATH, "r", encoding="utf-8") as f:
            return f.read().strip() == "1"
    except Exception:
        return False


def read_anim_state():
    try:
        with open(ANIM_STATE_PATH, "r", encoding="utf-8") as f:
            st = f.read().strip().lower()
        if st in ("on", "fast", "still", "idle"):
            return st
    except Exception:
        pass
    return "on"


def write_anim_state(state):
    try:
        os.makedirs(CONFIG_DIR, exist_ok=True)
        with open(ANIM_STATE_PATH, "w", encoding="utf-8") as f:
            f.write(state + "\n")
    except Exception:
        pass


def read_last_activity():
    try:
        with open(LAST_ACTIVITY_PATH, "r", encoding="utf-8") as f:
            return float(f.read().strip())
    except Exception:
        return time.time()


def write_last_activity(ts=None):
    try:
        os.makedirs(CONFIG_DIR, exist_ok=True)
        with open(LAST_ACTIVITY_PATH, "w", encoding="utf-8") as f:
            f.write(f"{int(ts if ts is not None else time.time())}\n")
    except Exception:
        pass


def write_pid():
    try:
        os.makedirs(CONFIG_DIR, exist_ok=True)
        with open(ANIM_PID_PATH, "w", encoding="utf-8") as f:
            f.write(f"{os.getpid()}\n")
    except Exception:
        pass


def load_portrait(path):
    with open(path, "r", encoding="utf-8") as f:
        data = json.load(f)
    return data["cols"], data["rows"], data["grid"]


def load_live_status():
    try:
        with open(LIVE_STATUS_PATH, "r", encoding="utf-8") as f:
            data = json.load(f)
        if isinstance(data, dict):
            return data
    except Exception:
        pass
    return {"busy": False, "state": "IDLE", "live_line": "", "actions": []}


def read_mode():
    try:
        with open(MODE_PATH, "r", encoding="utf-8") as f:
            mode = f.read().strip().lower()
        if mode in ("agy", "gemini"):
            return mode
    except Exception:
        pass
    return "agy"


def get_node_label():
    user = getpass.getuser()
    host = platform.node().split(".")[0] or "host"
    if IS_MAC:
        try:
            chip = subprocess.check_output(
                ["sysctl", "-n", "machdep.cpu.brand_string"],
                stderr=subprocess.DEVNULL,
                text=True,
                timeout=1,
            ).strip().replace("Apple ", "").upper() or "MACOS"
        except Exception:
            chip = "MACOS"
        return f"{user}@{host}  {C_SLATE}[{chip}]"
    if IS_WIN:
        return f"{user}@{host}  {C_SLATE}[WINDOWS]"
    session_tag = "WAYLAND" if os.environ.get("WAYLAND_DISPLAY") else ("X11" if os.environ.get("DISPLAY") else "LINUX")
    return f"{user}@{host}  {C_SLATE}[{session_tag}]"


def read_cpu_times():
    if IS_WIN:
        try:
            import ctypes

            class FILETIME(ctypes.Structure):
                _fields_ = [("low", ctypes.c_uint32), ("high", ctypes.c_uint32)]

            def ft_val(ft):
                return (ft.high << 32) | ft.low

            idle, kernel, user = FILETIME(), FILETIME(), FILETIME()
            if ctypes.windll.kernel32.GetSystemTimes(
                ctypes.byref(idle), ctypes.byref(kernel), ctypes.byref(user)
            ):
                k, u, i = ft_val(kernel), ft_val(user), ft_val(idle)
                return k + u, i
        except Exception:
            pass
        return 0, 0
    try:
        with open("/proc/stat", "r", encoding="utf-8") as f:
            parts = f.readline().split()[1:]
        vals = [int(x) for x in parts[:8]]
        idle = vals[3] + (vals[4] if len(vals) > 4 else 0)
        return sum(vals), idle
    except Exception:
        return 0, 0


def read_mac_cpu_pct():
    try:
        out = subprocess.check_output(
            ["ps", "-A", "-o", "%cpu"],
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=1.5,
        )
        total = 0.0
        for line in out.splitlines()[1:]:
            line = line.strip()
            if line:
                try:
                    total += float(line)
                except ValueError:
                    pass
        cores = os.cpu_count() or 1
        return max(0, min(100, int(round(total / cores))))
    except Exception:
        return 0


def read_mem_text():
    if IS_MAC:
        try:
            total_bytes = int(
                subprocess.check_output(
                    ["sysctl", "-n", "hw.memsize"],
                    stderr=subprocess.DEVNULL,
                    text=True,
                    timeout=1,
                ).strip()
            )
            vm = subprocess.check_output(
                ["vm_stat"], stderr=subprocess.DEVNULL, text=True, timeout=1
            )
            ps_match = re.search(r"page size of (\d+) bytes", vm)
            page_size = int(ps_match.group(1)) if ps_match else 16384
            pages = {}
            for line in vm.splitlines():
                m = re.match(r"([^:]+):\s+(\d+)\.", line)
                if m:
                    pages[m.group(1).strip()] = int(m.group(2))
            used_pages = (
                pages.get("Pages active", 0)
                + pages.get("Pages wired down", 0)
                + pages.get("Pages occupied by compressor", 0)
            )
            used_bytes = used_pages * page_size
            pct = int(round(used_bytes * 100 / max(1, total_bytes)))
            return f"{used_bytes / 1073741824:.1f} / {total_bytes / 1073741824:.1f} GiB ({pct}%)"
        except Exception:
            return "n/a"
    if IS_WIN:
        try:
            import ctypes

            class MEMORYSTATUSEX(ctypes.Structure):
                _fields_ = [
                    ("dwLength", ctypes.c_uint32),
                    ("dwMemoryLoad", ctypes.c_uint32),
                    ("ullTotalPhys", ctypes.c_uint64),
                    ("ullAvailPhys", ctypes.c_uint64),
                    ("ullTotalPageFile", ctypes.c_uint64),
                    ("ullAvailPageFile", ctypes.c_uint64),
                    ("ullTotalVirtual", ctypes.c_uint64),
                    ("ullAvailVirtual", ctypes.c_uint64),
                    ("ullAvailExtendedVirtual", ctypes.c_uint64),
                ]

            stat = MEMORYSTATUSEX()
            stat.dwLength = ctypes.sizeof(MEMORYSTATUSEX)
            if ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(stat)):
                total = stat.ullTotalPhys
                used = total - stat.ullAvailPhys
                return f"{used / 1073741824:.1f} / {total / 1073741824:.1f} GiB ({stat.dwMemoryLoad}%)"
        except Exception:
            pass
        return "n/a"
    try:
        info = {}
        with open("/proc/meminfo", "r", encoding="utf-8") as f:
            for line in f:
                k, v = line.split(":", 1)
                info[k] = int(v.strip().split()[0])
        total = info.get("MemTotal", 1)
        avail = info.get("MemAvailable", 0)
        used = total - avail
        pct = int(round(used * 100 / total))
        return f"{used / 1048576:.1f} / {total / 1048576:.1f} GiB ({pct}%)"
    except Exception:
        return "n/a"


def build_rain_drops(rows, cols, count=11):
    rng = random.Random(2049)
    return [
        [rng.randrange(0, cols), rng.uniform(0, rows), rng.uniform(0.28, 0.72)]
        for _ in range(count)
    ]


def step_rain(drops, rows, cols):
    grid = [[0] * cols for _ in range(rows)]
    for d in drops:
        x, y, speed = d
        d[1] = (y + speed) % (rows + 3)
        head = int(d[1])
        if 0 <= head < rows:
            grid[head][x] = 2
        tail = head - 1
        if 0 <= tail < rows:
            grid[tail][x] = 1
    return grid


def clamp8(v):
    if v < 0:
        return 0
    if v > 255:
        return 255
    return int(v)


def render_portrait_line(row_data, row_idx, p_rows, p_cols, tick, glitch_rows, rain_grid, mode="agy", is_fast=False):
    out = []
    last_col = None
    scan_pos = (tick * (0.45 if is_fast else 0.65)) % (p_rows + 8)
    dist = abs(row_idx - scan_pos)
    scan_boost = max(0.0, 1.0 - dist / 2.2) * 0.38
    pulse = (0.96 + 0.08 * math.sin(tick * 0.16)) if is_fast else 1.0
    is_glitch = row_idx in glitch_rows
    shift = glitch_rows[row_idx] if is_glitch else 0

    for col in range(p_cols):
        src_col = col - shift
        if 0 <= src_col < p_cols:
            ch, r, g, b = row_data[src_col]
        else:
            ch, r, g, b = " ", 0, 0, 0

        if ch == " ":
            rv = rain_grid[row_idx][col]
            if rv == 2:
                if last_col != "RB":
                    out.append(C_RAIN_BRIGHT)
                    last_col = "RB"
                out.append("│")
            elif rv == 1:
                if last_col != "R":
                    out.append(C_RAIN)
                    last_col = "R"
                out.append("┊")
            else:
                out.append(" ")
            continue

        if is_glitch:
            if mode == "agy":
                if col % 2 == 0:
                    rr, gg, bb = clamp8(r + 120), clamp8(g * 0.45), clamp8(b * 0.6 + 20)
                else:
                    rr, gg, bb = clamp8(r * 0.65 + 60), clamp8(g + 25), clamp8(b + 35)
            else:
                if col % 2 == 0:
                    rr, gg, bb = clamp8(r + 120), clamp8(g * 0.5), clamp8(b + 80)
                else:
                    rr, gg, bb = clamp8(r * 0.3), clamp8(g + 90), clamp8(b + 100)
            glyph = ch
        else:
            mult = pulse + scan_boost
            if mode == "agy":
                rr = clamp8(r * mult + (42 if scan_boost > 0.15 else 0))
                gg = clamp8(g * mult + (16 if scan_boost > 0.15 else 0))
                bb = clamp8(b * mult + (18 if scan_boost > 0.15 else 0))
            else:
                rr = clamp8(r * mult + (18 if scan_boost > 0.15 else 0))
                gg = clamp8(g * mult + (32 if scan_boost > 0.15 else 0))
                bb = clamp8(b * mult + (42 if scan_boost > 0.15 else 0))
            if ch in "#%@" and (tick + col + row_idx) % 23 == 0:
                rr, gg, bb = clamp8(rr + 50), clamp8(gg + 50), clamp8(bb + 50)
                glyph = "*"
            else:
                glyph = ch
        # Quantize slightly to 4-step buckets so adjacent characters reuse ANSI codes (cuts PTY bytes ~70%)
        # Quantize glitch colors to 16-step buckets so every frame stays tiny and streams smoothly through tmux
        key = (rr & 0xF0, gg & 0xF0, bb & 0xF0)
        if last_col != key:
            out.append(f"\033[38;2;{key[0]};{key[1]};{key[2]}m")
            last_col = key
        out.append(glyph)
    return "".join(out)


def render_still_portrait_line(row_data, row_idx, p_cols, mode="agy"):
    """Crisp, serene still portrait with clean high-contrast lighting and subtle static starlight."""
    out = []
    last_col = None
    # Subtle curated static starlight dots in background corners so the still feels atmospheric & complete
    STATIC_STARS = {(4, 2), (33, 3), (3, 13), (35, 11), (31, 1)}
    for col in range(p_cols):
        ch, r, g, b = row_data[col]
        if ch == " ":
            if (col, row_idx) in STATIC_STARS:
                if last_col != "STAR":
                    out.append(C_CYAN_DIM)
                    last_col = "STAR"
                out.append("·")
            else:
                out.append(" ")
            continue
        # Harmonious lifted still tone (no scanline band, no glitch jitter)
        if mode == "agy":
            rr = clamp8(r * 1.06 + 8)
            gg = clamp8(g * 1.04 + 4)
            bb = clamp8(b * 1.05 + 5)
        else:
            rr = clamp8(r * 1.04 + 4)
            gg = clamp8(g * 1.06 + 8)
            bb = clamp8(b * 1.08 + 10)
        key = (rr & 0xFC, gg & 0xFC, bb & 0xFC)
        if last_col != key:
            out.append(f"\033[38;2;{key[0]};{key[1]};{key[2]}m")
            last_col = key
        out.append(ch)
    return "".join(out)


GLITCH_GLYPHS = "▓▒░█╬╪╫┼#/\\$%@=*~^!:"


def render_glitch_transition_line(old_row, new_row, row_idx, p_rows, p_cols, progress, rng, to_mode="gemini"):
    """Render one horizontal scanline during a cyberpunk glitch-morph transition (progress in 0.0..1.0)."""
    # Intensity peaks in the middle (0.35..0.65) and tapers cleanly at start/end
    intensity = math.sin(progress * math.pi)
    sweep_row = progress * (p_rows + 2) - 1.0
    dist_sweep = abs(row_idx - sweep_row)
    on_sweep = dist_sweep < 1.35

    # Decide whether this row pulls primarily from old or new portrait (sweep + noisy crossover)
    row_bias = 1.0 if row_idx < sweep_row else 0.0
    if progress < 0.25:
        use_new = rng.random() < (progress * 0.6)
    elif progress > 0.78:
        use_new = rng.random() < (0.85 + (progress - 0.78) * 0.7)
    else:
        use_new = (rng.random() < (0.55 * progress + 0.45 * row_bias))

    # Horizontal slice tearing (strongest in middle frames, tightens to ±1 at end)
    max_shift = int(round(1 + 5 * intensity))
    tear_prob = 0.25 + 0.65 * intensity
    shift = rng.randint(-max_shift, max_shift) if (on_sweep or rng.random() < tear_prob) else 0
    if progress > 0.85 and abs(shift) > 1:
        shift = 1 if shift > 0 else -1

    # Chromatic aberration split mode for this scanline
    chroma_mode = 0
    if on_sweep:
        chroma_mode = 3  # bright electric flash on the morphing scanline
    elif abs(shift) >= 2 or rng.random() < (0.45 * intensity):
        chroma_mode = rng.choice([1, 2])  # 1 = neon magenta/red split, 2 = electric cyan split

    noise_prob = (0.30 if on_sweep else 0.14) * intensity
    src_row = new_row if use_new else old_row
    alt_row = old_row if use_new else new_row

    out = []
    last_col = None
    for col in range(p_cols):
        # Occasional per-cell bleed from the other character during peak morph
        if 0.28 < progress < 0.72 and rng.random() < 0.16 * intensity:
            cell_row = alt_row
        else:
            cell_row = src_row

        src_col = col - shift
        if 0 <= src_col < p_cols:
            ch, r, g, b = cell_row[src_col]
        else:
            ch, r, g, b = " ", 0, 0, 0

        # Crackling static burst on empty background or sweep band
        if ch == " ":
            if on_sweep and rng.random() < 0.28:
                glyph = rng.choice("─═━░▒")
                rr, gg, bb = (0, 238, 255) if to_mode == "gemini" else (255, 68, 152)
            elif rng.random() < (0.045 * intensity):
                glyph = rng.choice("░▒·:")
                rr, gg, bb = (40, 150, 180) if rng.random() < 0.6 else (180, 45, 110)
            else:
                out.append(" ")
                continue
        else:
            glyph = rng.choice(GLITCH_GLYPHS) if rng.random() < noise_prob else ch
            if chroma_mode == 3:
                # High-energy degauss flash
                if to_mode == "gemini":
                    rr, gg, bb = clamp8(r * 0.5 + 110), clamp8(g * 0.7 + 165), clamp8(b * 0.8 + 200)
                else:
                    rr, gg, bb = clamp8(r * 0.8 + 190), clamp8(g * 0.5 + 90), clamp8(b * 0.7 + 140)
            elif chroma_mode == 1:
                # Magenta/crimson chromatic channel shift
                if col % 2 == 0:
                    rr, gg, bb = clamp8(r + 140), clamp8(g * 0.30), clamp8(b * 0.65 + 70)
                else:
                    rr, gg, bb = clamp8(r * 0.35), clamp8(g + 115), clamp8(b + 145)
            elif chroma_mode == 2:
                # Electric cyan chromatic shift
                if col % 2 == 0:
                    rr, gg, bb = clamp8(r * 0.25), clamp8(g + 125), clamp8(b + 150)
                else:
                    rr, gg, bb = clamp8(r + 120), clamp8(g * 0.45), clamp8(b + 90)
            else:
                rr, gg, bb = clamp8(r * 1.1), clamp8(g * 1.1), clamp8(b * 1.1)

        # Quantize glitch colors to 16-step buckets so every frame stays tiny and streams smoothly through tmux
        key = (rr & 0xF0, gg & 0xF0, bb & 0xF0)
        if last_col != key:
            out.append(f"\033[38;2;{key[0]};{key[1]};{key[2]}m")
            last_col = key
        out.append(glyph)
    return "".join(out)


def glitch_title_text(from_mode, to_mode, progress, rng):
    src = "GEMINI" if from_mode == "gemini" else "ANTIGRAVITY"
    dst = "GEMINI" if to_mode == "gemini" else "ANTIGRAVITY"
    target_len = int(round(len(src) + (len(dst) - len(src)) * progress))
    base = dst if progress >= 0.5 else src
    intensity = math.sin(progress * math.pi)
    chars = []
    for i in range(max(1, target_len)):
        if rng.random() < (0.58 * intensity):
            chars.append(rng.choice("▓▒░#/$%@X01"))
        elif i < len(base):
            chars.append(base[i])
        else:
            chars.append(rng.choice("░▒·"))
    return "".join(chars)


def render_hud_lines(width, height, tick, cpu_pct, mem_text, now_str, date_str, node_label, mode="agy", anim_state="on", live_status=None, title_override=None):
    rule = f"{C_CYAN_DIM}" + ("─" * max(0, min(width - 2, 58)))
    title = title_override if title_override is not None else ("GEMINI" if mode == "gemini" else "ANTIGRAVITY")
    if anim_state in ("still", "idle"):
        status_line = f"{C_CYAN}◈ STILL    {C_SLATE}|  {C_CYAN_SOFT}GHOST IN THE SHELL{RESET}{BG_BLACK}"
    elif anim_state == "fast":
        pulse = "●" if (tick // 5) % 2 == 0 else "○"
        status_line = f"{C_MAGENTA}{pulse} RUNNING  {C_SLATE}|  {C_CYAN_SOFT}GHOST IN THE SHELL{RESET}{BG_BLACK}"
    else:
        pulse = "●" if (tick // 5) % 2 == 0 else "○"
        status_line = f"{C_GREEN}{pulse} WALKING  {C_SLATE}|  {C_CYAN_SOFT}GHOST IN THE SHELL{RESET}{BG_BLACK}"

    st = live_status or {}
    is_busy = bool(st.get("busy", False))
    state_lbl = str(st.get("state") or ("WORKING" if is_busy else "IDLE")).upper()
    live_line = str(st.get("live_line") or "").strip()
    actions = [str(a).strip() for a in (st.get("actions") or []) if str(a).strip()]
    plan = [p for p in (st.get("plan") or []) if isinstance(p, dict) and str(p.get("title") or "").strip()]

    wrap_w = max(16, min(width - 2, 56))
    header_rows = 6
    max_status_lines = max(1, height - header_rows)
    activity_lines = []
    spin_chars = "⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏"
    sp = spin_chars[tick % len(spin_chars)]

    if plan:
        done_cnt = sum(1 for p in plan if str(p.get("status", "")).lower() == "done")
        total_cnt = len(plan)
        if is_busy:
            activity_lines.append(f"{C_MAGENTA}{sp} {C_CYAN}PLAN  {C_SLATE}//  {done_cnt}/{total_cnt}{RESET}{BG_BLACK}")
        else:
            activity_lines.append(f"{C_GREEN}✓ {C_CYAN_DIM}PLAN  {C_SLATE}//  {done_cnt}/{total_cnt}{RESET}{BG_BLACK}")

        # Wrap every step cleanly across available rows without cutting off sentences!
        avail_rows = max_status_lines - len(activity_lines)
        full_wrapped = [textwrap.wrap(str(p.get("title", "")).strip(), width=wrap_w) or [""] for p in plan]
        fits_full = sum(len(w) for w in full_wrapped) <= avail_rows

        for p, wlines in zip(plan, full_wrapped):
            if len(activity_lines) >= max_status_lines:
                break
            p_status = str(p.get("status", "pending")).lower()
            title_txt = str(p.get("title", "")).strip()

            if fits_full:
                lines_to_draw = wlines
            elif p_status == "in_progress":
                lines_to_draw = wlines[:2]
            else:
                # Only truncate if the total wrapped plan actually exceeds all 10 available rows
                lines_to_draw = [wlines[0] if len(wlines) == 1 else (title_txt[: max(1, wrap_w - 1)] + "…")]

            if p_status == "done":
                icon, text_col = f"{C_GREEN}✓ ", C_SLATE
            elif p_status == "in_progress":
                icon, text_col = f"{C_MAGENTA}▸ ", C_WHITE
            elif p_status == "failed":
                icon, text_col = f"{C_MAGENTA}✗ ", C_WHITE
            elif p_status == "skipped":
                icon, text_col = f"{C_SLATE}- ", C_SLATE
            else:
                icon, text_col = f"{C_CYAN_DIM}○ ", C_CYAN_SOFT

            for wi, ln in enumerate(lines_to_draw):
                if len(activity_lines) >= max_status_lines:
                    break
                pfx = icon if wi == 0 else "  "
                activity_lines.append(f"{pfx}{text_col}{ln}{RESET}{BG_BLACK}")
    elif is_busy:
        activity_lines.append(f"{C_MAGENTA}{sp} {C_CYAN}{state_lbl}{RESET}{BG_BLACK}")
        if live_line:
            wrapped = textwrap.wrap(live_line, width=wrap_w)[:3]
            for i, ln in enumerate(wrapped):
                pfx = f"{C_MAGENTA}▸ " if i == 0 else "  "
                activity_lines.append(f"{pfx}{C_CYAN_SOFT}{ln}{RESET}{BG_BLACK}")
        rem = max_status_lines - len(activity_lines)
        if rem > 0 and actions:
            for act in actions[-rem:]:
                short = act if len(act) <= wrap_w else (act[: max(1, wrap_w - 1)] + "…")
                activity_lines.append(f"{C_CYAN_DIM}· {C_SLATE}{short}{RESET}{BG_BLACK}")
    else:
        if actions:
            activity_lines.append(f"{C_GREEN}✓ {C_CYAN_DIM}READY  {C_SLATE}//  {len(actions)} step{'s' if len(actions) != 1 else ''}{RESET}{BG_BLACK}")
            rem = max_status_lines - len(activity_lines)
            for act in actions[-min(rem, 8):]:
                short = act if len(act) <= wrap_w else (act[: max(1, wrap_w - 1)] + "…")
                activity_lines.append(f"{C_CYAN_DIM}· {C_SLATE}{short}{RESET}{BG_BLACK}")
        else:
            activity_lines.append(f"{C_CYAN_DIM}>> {C_SLATE}READY{RESET}{BG_BLACK}")

    lines = [
        f"{C_CYAN}{title} {C_MAGENTA}// {C_WHITE}ASSISTANT{RESET}{BG_BLACK}",
        status_line,
        rule,
        f"{C_CYAN_DIM}TIME   {C_WHITE}{now_str}  {C_SLATE}//  {C_CYAN_SOFT}{date_str}",
        f"{C_CYAN_DIM}CPU    {C_CYAN_SOFT}{cpu_pct:2d}%   {C_CYAN_DIM}MEM  {C_GREEN}{mem_text}",
        rule,
    ] + activity_lines[:max_status_lines]
    while len(lines) < height:
        lines.append("")
    return lines[:height]


def is_on_battery_mac():
    if not IS_MAC:
        return False
    try:
        out = subprocess.check_output(["pmset", "-g", "ps"], stderr=subprocess.DEVNULL, text=True, timeout=1)
        return "Battery Power" in out
    except Exception:
        return False


def is_display_asleep_mac():
    if not IS_MAC:
        return False
    try:
        out = subprocess.check_output(
            ["ioreg", "-r", "-d", "1", "-n", "IODisplayWrangler"],
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=1,
        )
        # CurrentPowerState < 4 means display is dimmed/asleep
        m = re.search(r'"CurrentPowerState"\s*=\s*(\d+)', out)
        return bool(m and int(m.group(1)) < 4)
    except Exception:
        return False


def sleep_interruptible(seconds):
    """True zero-wakeup sleep via select() that exits in <0.1ms on SIGUSR1/SIGTERM."""
    global wake_requested
    if not running or wake_requested or seconds <= 0:
        return
    try:
        r, _, _ = select.select([_WAKE_R], [], [], seconds)
        if r:
            try:
                while os.read(_WAKE_R, 1024):
                    pass
            except BlockingIOError:
                pass
    except Exception:
        pass


def main():
    global wake_requested
    signal.signal(signal.SIGINT, _stop)
    if hasattr(signal, "SIGTERM"):
        signal.signal(signal.SIGTERM, _stop)
    if hasattr(signal, "SIGUSR1"):
        signal.signal(signal.SIGUSR1, _wake)

    write_pid()
    if not os.path.exists(ANIM_STATE_PATH):
        write_anim_state("on")
    if not os.path.exists(LAST_ACTIVITY_PATH):
        write_last_activity()

    p_gemini = load_portrait(PORTRAIT_GEMINI_PATH)
    p_agy = load_portrait(PORTRAIT_AGY_PATH) if os.path.exists(PORTRAIT_AGY_PATH) else p_gemini
    portraits = {"gemini": p_gemini, "agy": p_agy}
    mode = read_mode()
    p_cols, p_rows, p_grid = portraits[mode]
    drops = build_rain_drops(p_rows, p_cols, count=11)
    node_label = get_node_label()

    sys.stdout.write(ALT_ON + HIDE_CURSOR + BG_BLACK + CLEAR)
    sys.stdout.flush()

    prev_total, prev_idle = read_cpu_times()
    cpu_pct = read_mac_cpu_pct() if IS_MAC else 0
    mem_text = read_mem_text()
    tick = 0
    next_glitch = random.randint(20, 45)
    active_glitch = {}
    glitch_end = -1
    last_stat = time.monotonic()
    last_power_check = 0.0
    on_battery = is_on_battery_mac()
    display_asleep = False
    prev_size = (0, 0)
    prev_rows_rendered = {}
    transition = None  # dict: from_mode, to_mode, step, total_steps

    try:
        while running:
            wake_requested = False
            now = time.monotonic()

            # True zero-CPU deep sleep while desktop widgets are flipped hidden (Option+W)
            if is_flip_sleeping():
                sleep_interruptible(3600.0)
                continue

            # Check power state & display sleep every 45s (skip during glitch transition so zero subprocess stalls occur)
            if transition is None and now - last_power_check >= 45.0:
                on_battery = is_on_battery_mac()
                display_asleep = is_display_asleep_mac()
                last_power_check = now

            if display_asleep:
                sleep_interruptible(15.0)
                continue

            # Determine animation state + 15-minute inactivity auto-freeze
            anim_state = read_anim_state()
            if anim_state in ("on", "fast"):
                idle_elapsed = time.time() - read_last_activity()
                if idle_elapsed >= IDLE_FREEZE_SECONDS:
                    anim_state = "idle"
                    write_anim_state("idle")

            is_still = anim_state in ("still", "idle")
            is_fast = anim_state == "fast"

            term = shutil.get_terminal_size((106, 18))
            cols, rows = term.columns, term.lines
            if (cols, rows) != prev_size:
                prev_size = (cols, rows)
                prev_rows_rendered.clear()
                sys.stdout.write(BG_BLACK + CLEAR)

            # Refresh CPU / MEM every 15s when live, or every 60s when still (skip during glitch transition!)
            stat_interval = 60.0 if is_still else 15.0
            if transition is None and now - last_stat >= stat_interval:
                if IS_MAC:
                    cpu_pct = read_mac_cpu_pct()
                else:
                    cur_total, cur_idle = read_cpu_times()
                    dt = cur_total - prev_total
                    di = cur_idle - prev_idle
                    if dt > 0:
                        cpu_pct = max(0, min(100, int(round((dt - di) * 100 / dt))))
                    prev_total, prev_idle = cur_total, cur_idle
                mem_text = read_mem_text()
                last_stat = now

            dt_now = datetime.now()
            # In still mode show HH:MM (updates once per minute -> near-zero PTY traffic & 0% CPU)
            now_str = dt_now.strftime("%H:%M") if is_still else dt_now.strftime("%H:%M:%S")
            date_str = dt_now.strftime("%Y-%m-%d")

            desired_mode = read_mode()
            if desired_mode != mode:
                prev_m = transition["to_mode"] if transition else mode
                transition = {
                    "from_mode": prev_m,
                    "to_mode": desired_mode,
                    "step": 0,
                    "total_steps": 8,
                }
                mode = desired_mode

            p_cols, p_rows, p_grid = portraits[mode]
            hud_width = max(10, cols - p_cols - 2)
            live_status = load_live_status()

            in_transition = transition is not None
            trans_rng = random.Random(int(time.monotonic() * 100000) ^ tick) if in_transition else None
            title_override = None
            if in_transition:
                prog = (transition["step"] + 1) / float(transition["total_steps"])
                title_override = glitch_title_text(transition["from_mode"], transition["to_mode"], prog, trans_rng)

            hud = render_hud_lines(
                hud_width, p_rows, tick, cpu_pct, mem_text, now_str, date_str, node_label,
                mode=mode, anim_state=anim_state, live_status=live_status, title_override=title_override
            )

            if not is_still and not in_transition:
                if tick == next_glitch:
                    base = random.randrange(2, p_rows - 3)
                    shift = random.choice([-1, 1])
                    active_glitch = {base: shift, base + 1: -shift}
                    glitch_end = tick + (2 if is_fast else 1)
                    next_glitch = tick + (random.randint(45, 90) if is_fast else random.randint(25, 55))
                elif tick >= glitch_end:
                    active_glitch = {}
                rain_grid = step_rain(drops, p_rows, p_cols)
            else:
                active_glitch = {}
                rain_grid = None

            # Diff-only rendering: emit only lines whose rendered content changed!
            buf = []
            pad_top = 1 if rows >= p_rows + 1 else 0
            max_p = min(p_rows, max(0, rows - pad_top))
            old_grid = portraits[transition["from_mode"]][2] if in_transition else None
            new_grid = portraits[transition["to_mode"]][2] if in_transition else None
            trans_prog = ((transition["step"] + 1) / float(transition["total_steps"])) if in_transition else 0.0

            for r in range(max_p):
                if in_transition:
                    p_line = render_glitch_transition_line(
                        old_grid[r], new_grid[r], r, p_rows, p_cols,
                        trans_prog, trans_rng, to_mode=transition["to_mode"]
                    )
                elif is_still:
                    p_line = render_still_portrait_line(p_grid[r], r, p_cols, mode=mode)
                else:
                    p_line = render_portrait_line(
                        p_grid[r], r, p_rows, p_cols, tick, active_glitch, rain_grid, mode=mode, is_fast=is_fast
                    )
                h_line = hud[r] if cols >= p_cols + 18 else ""
                sep = "  " if cols >= p_cols + 18 else ""
                full_line = p_line + sep + h_line
                if prev_rows_rendered.get(r) != full_line:
                    prev_rows_rendered[r] = full_line
                    buf.append(goto(pad_top + r + 1, 1) + BG_BLACK + full_line + BG_BLACK + "\033[K")

            if buf:
                sys.stdout.write("".join(buf) + RESET)
                sys.stdout.flush()

            if in_transition:
                transition["step"] += 1
                if transition["step"] >= transition["total_steps"]:
                    transition = None
                tick += 1
                time.sleep(0.065)
            elif is_still:
                # True 0-CPU idle wait; wakes instantly on SIGUSR1 (click portrait, typing, Option+Q, or live thinking update!)
                if live_status.get("busy"):
                    tick += 1
                    sleep_interruptible(0.35)
                else:
                    sleep_interruptible(15.0)
            elif is_fast:
                tick += 1
                sleep_interruptible(0.12)
            else:
                tick += 1
                sleep_interruptible(0.65 if on_battery else 0.38)
    finally:
        sys.stdout.write(RESET + SHOW_CURSOR + ALT_OFF)
        sys.stdout.flush()


if __name__ == "__main__":
    main()
