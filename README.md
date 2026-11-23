# Fedora Cinnamon Setup

One script that turns a fresh **Fedora Cinnamon** install into a tuned gaming desktop for a PC
with an **AMD Ryzen CPU** and an **NVIDIA GPU**. It works with any number of monitors.

## What it sets up

**System**
- Fedora updates, RPM Fusion (free + nonfree)
- NVIDIA driver (akmod) with CUDA and the 32-bit libraries Steam needs, built for every kernel
- [CachyOS kernel](https://copr.fedorainfracloud.org/coprs/bieszczaders/kernel-cachyos/) as the default boot entry.
  The Fedora kernel stays in the boot menu as a fallback. A small hook keeps CachyOS as the
  default after Fedora kernel updates.
- Kernel options `zswap.enabled=0 nmi_watchdog=0`
- Memory tuning (dirty-page limits, swappiness for zram, VFS cache)
- `kyber` I/O scheduler for NVMe, `noatime` on btrfs
- CPU frequency fallback (`acpi-cpufreq`) when the BIOS has CPPC turned off
- NVIDIA: OpenGL settings for smooth window dragging, a 12 GB shader cache, a minimum GPU clock,
  and PowerMizer "Prefer Maximum Performance"
- "Performance" power profile (tuned `throughput-performance`)
- Turns off services a gaming desktop doesn't use
- Apps: Steam, Lutris, Discord, Brave, GameMode, MangoHud, Claude Code

**Desktop**
- Mint-Y-Dark-Orange theme, Mint-Y-Yaru icons, dark mode
- [Bibata Modern Classic](https://github.com/ful1e5/Bibata_Cursor) cursor **with a soft drop
  shadow** (right and below). `files/make-bibata-cursors.py` builds this
  `Bibata-Modern-Classic-Shadow` theme from Bibata's original vector drawings (v2.0.7 source,
  checksum-verified), at all 14 sizes and with the animated cursors. Plain Bibata is installed
  too, as a fallback. To change the shadow, edit `SHADOW_DX`/`SHADOW_DY`/`SHADOW_BLUR`/
  `SHADOW_OPACITY` at the top of that file.
- `cursor-shake`: shake the mouse and the pointer grows so you can find it, like KDE Plasma.
  The more you keep moving, the bigger it gets (up to 8×). It shrinks back when you hold the
  mouse still or click. It stays sharp at any size (shadow included) because it draws from the
  same vector drawings. Settings are in `~/.config/cursor-shake.conf`.
- **Screenshots like Windows 11:** press Print and every monitor freezes and darkens. Drag over
  any area, on any monitor, and let go. The screenshot is copied to the clipboard and saved as
  `~/Pictures/Screenshots/Screenshot YYYY-MM-DD HHMMSS.png`. A notification shows it, and
  clicking it opens the picture. Esc or right-click cancels. This is `files/screen-snip`, a small
  script. After a capture it keeps running in the background, without a window, until something
  else is copied, because on X11 a copied image lives in the program that copied it.
  Shift+Print stays Cinnamon's own "save an area" shortcut.
- Num Lock on, event sounds off, power button shuts down
- Fullscreen games bypass the compositor
- **A taskbar on every monitor.** The main monitor gets the full taskbar and the others get
  menu, show desktop, window list and clock. Every window list shows the apps from all monitors.

## How to use

0. In the BIOS, turn **Secure Boot off**. The CachyOS kernel and the NVIDIA driver are not
   signed, so they won't load with it on. The script checks this and stops if it's on.
1. Install Fedora Cinnamon, log in, and plug in all your monitors.
2. Open a terminal and run, as your normal user (not with sudo):

   ```bash
   sudo dnf install -y git
   git clone https://github.com/Diginaat/Fedora-Cinnamon-Setup.git
   cd Fedora-Cinnamon-Setup
   bash setup.sh
   ```

   It takes about 15-30 minutes. Reboot when it's done.

You can also run one part at a time:

| Command | What it does |
|---|---|
| `bash setup.sh` | everything |
| `bash setup.sh system` | updates, drivers, kernel, tuning and apps |
| `bash setup.sh desktop` | theme, cursor and taskbars |
| `bash setup.sh taskbar` | only the taskbars (run again after adding a monitor) |

It is safe to run again: nothing gets added twice.

## BIOS settings worth changing

Linux can't change these. Names differ per motherboard brand.

- **RAM profile:** XMP / EXPO / DOCP / A-XMP → Profile 1. Without it RAM often runs at 2133 MT/s.
- **CPU clock control:** AMD Cool'n'Quiet = Enabled, and under AMD CBS → NBIO Common Options →
  SMU Common Options: CPPC = Enabled, CPPC Preferred Cores = Enabled. This lets Linux use `amd-pstate`.
- **Resizable BAR:** Above 4G Decoding = Enabled, Re-Size BAR Support = Enabled/Auto.

## Check after the reboot

```bash
uname -r                                                    # ends in .cachyos...x86_64
nvidia-smi                                                  # shows your GPU
cat /sys/devices/system/cpu/cpufreq/policy0/scaling_driver  # amd-pstate-epp is best
```

In Steam, per game: Properties → Launch Options → `gamemoderun %command%`
