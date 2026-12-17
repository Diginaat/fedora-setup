# Fedora Cinnamon Setup

One script that turns a fresh **Fedora Cinnamon** install into a tuned gaming desktop for a PC
with an **AMD Ryzen CPU** and an **NVIDIA GPU**. It works with any number of monitors.

## What it sets up

**System**
- Fedora updates, RPM Fusion (free + nonfree)
- NVIDIA driver (akmod) with CUDA and the 32-bit libraries Steam needs, built for every kernel
- NVIDIA's CUDA toolkit (`nvcc`, cuBLAS and the rest; several GB) from NVIDIA's own repository.
  When NVIDIA has no repository for this Fedora yet, the newest earlier one is used, and the
  script moves to the right one once it exists. NVIDIA's driver packages from that repository
  are blocked, so the driver always stays RPM Fusion's. `nvcc` is on the PATH after the next
  login (`/etc/profile.d/cuda.sh`).
- A [kernel choice](#kernel-choice) with a boot preference that persists across updates.
- Kernel options `zswap.enabled=0 nmi_watchdog=0`
- Full preemption (`preempt=full`) on the running, stock and selected kernels when they support dynamic preemption.
  A kernel-install hook applies it to future dynamic-preemption kernels after installation.
  Reboot to activate the boot option.
- Memory tuning (dirty-page limits, swappiness for zram, VFS cache)
- `kyber` I/O scheduler for NVMe, `noatime` on btrfs
- CPU frequency fallback (`acpi-cpufreq`) when the BIOS has CPPC turned off
- NVIDIA: OpenGL settings for smooth window dragging, a 12 GB shader cache, a minimum GPU clock,
  and PowerMizer "Prefer Maximum Performance"
- TuneD `latency-performance` profile for lower wake-up latency at higher idle power
- Turns off services a gaming desktop doesn't use

**Apps** (you pick them by category; see [Adding an app](#adding-an-app))

| Group | App | From |
|---|---|---|
| Games | Steam, Lutris, GameMode + MangoHud | RPM Fusion / Fedora |
| Internet | Brave Origin | Brave's repository |
| Internet | Discord | RPM Fusion |
| Media | VLC | Fedora |
| Media | Spotify | Flathub |
| Creative | Blender, newest LTS | blender.org, in `/opt/blender` (checksum-verified) |
| Creative | ArtCraft Launcher, newest | [storytold/craft-launcher](https://github.com/storytold/craft-launcher) releases |
| Creative | SculptForge, newest | [islandmed/SculptForge](https://github.com/islandmed/SculptForge) releases |
| Creative | Krita | Fedora |
| Creative | Tahoma2D, newest | [tahoma2d/tahoma2d](https://github.com/tahoma2d/tahoma2d) releases (checksum-verified), for your user in `~/.local/share/Tahoma2D`; updates keep your projects and settings |
| Development | Visual Studio Code | Microsoft's repository (signature-checked) |
| Development | Git + GitHub CLI, then sign in to GitHub in the browser; git uses that sign-in | Fedora |
| Development | Go, newest | go.dev, in `/usr/local/go` (checksum-verified) |
| Development | .NET SDKs: the newest LTS and the two versions before it (now 10, 9 and 8) | Microsoft, side by side in `/opt/dotnet` |
| Development | Docker Engine + Compose (`docker` works without sudo after the next login) | Docker's repository |
| AI | Claude Code | Anthropic's installer |
| AI | Codex | OpenAI's installer (checks every download's SHA-256) |
| AI | OpenCode, newest | [anomalyco/opencode](https://github.com/anomalyco/opencode) releases (checksum-verified), in `~/.opencode/bin` so `opencode upgrade` works |
| System | Snapper + Btrfs Assistant (Btrfs snapshots and graphical management, selected by default) | Fedora |
| System | Timeshift (optional) | Fedora |

The .NET versions come from Microsoft's own list, so they move along by themselves. Versions
Microsoft no longer supports (.NET 9 and 8 since 10 November 2026) are listed but not ticked.
Apps that are installed already start unticked. Ticking one updates it where that makes sense
(Blender, Go, .NET, Tahoma2D, the GitHub apps); unticking an app never removes it.

Every app goes in the start-menu section of its group, and only there: Creative → Graphics,
Media → Multimedia (Sound & Video), Development → Programming, Games → Games, Internet →
Internet. Apps don't always pick their own section well (the ArtCraft Launcher puts itself in
Accessories, Steam in both Games and Internet). The fix is a small file per app in
`~/.config/menus/pc-setup/`; the apps' own files are not changed, so it keeps working after updates.

**Desktop**
- Mint-Y-Dark-Orange theme, Mint-Y-Yaru icons, dark mode
- Wallpaper: the moon over the horizon, zoomed to fill every monitor. With an ultrawide monitor
  (21:9 or wider) it uses `files/over-the-horizonWide.png`, otherwise the 16:9 `files/over-the-horizon.png`
- [Bibata Modern Classic](https://github.com/ful1e5/Bibata_Cursor) cursor **with a soft drop
  shadow** (right and below). `files/make-bibata-cursors.py` builds this
  `Bibata-Modern-Classic-Shadow` theme from Bibata's original vector drawings (v2.0.7 source,
  checksum-verified), at all 14 sizes and with the animated cursors. Plain Bibata is installed
  too, as a fallback. To change the shadow, edit `SHADOW_DX`/`SHADOW_DY`/`SHADOW_BLUR`/
  `SHADOW_OPACITY` at the top of that file.
- `cursor-shake`: shake the mouse and the pointer grows so you can find it, like KDE Plasma.
  The more you keep moving, the bigger it gets (up to 8×). It shrinks back when you hold the
  mouse still or click. It stays sharp at any size (shadow included) because it draws from the
  same vector drawings. It never grows in games: not while a mouse button is held, not when the
  game hides the cursor, and on Wayland also not in fullscreen or borderless-fullscreen windows,
  Steam games, or while anything runs with GameMode. Settings are in `~/.config/cursor-shake.conf`.
  On X11 this is the `files/cursor-shake` program. On Wayland only Cinnamon itself can see and
  hide the pointer, so there it is the Cinnamon extension `files/cursor-shake@pc-setup`, which
  reads the same settings (each one stays idle in the other session). Wayland apps give Cinnamon
  a cursor picture rather than its name, so the extension recognises the picture by comparing
  it with the cursor theme's own images. While the pointer is at normal size, the extension
  checks for shakes at most once every 8 ms. It follows every movement while enlarged and
  clears shake history on button presses. The mouse polling rate stays unchanged.
- **Screenshots like Windows 11:** press Print and every monitor freezes and darkens. Drag over
  any area, on any monitor, and let go. The screenshot is copied to the clipboard and saved as
  `~/Pictures/Screenshots/Screenshot YYYY-MM-DD HHMMSS.png`. A notification shows it, and
  clicking it opens the picture. Esc or right-click cancels. This is `files/screen-snip`, a small
  script, and it works on X11 and Wayland. On X11 it keeps running in the background after a
  capture, without a window, until something else is copied, because there a copied image lives
  in the program that copied it. On Wayland, Cinnamon takes the screenshot (without its flash)
  and holds the copied image itself (`wl-copy` is the fallback). Cinnamon's window animations
  and window sounds are switched off for the selection overlay only, so it appears (in about
  0.2 s) and disappears instantly and silently.
  Shift+Print stays Cinnamon's own "save an area" shortcut.
- Num Lock on, event sounds off, power button shuts down
- Alt+click goes to the app instead of dragging the window (for apps that use Alt+click)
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
   git clone https://github.com/Diginaat/fedora-setup.git
   cd fedora-setup
   bash setup.sh
   ```

   Menus in the terminal ask what to set up, which apps to install (by category: type a
   category's number, then the numbers of the apps to tick or untick, and Enter when done),
   and X11 or Wayland. Then it runs, and at the end it shows a summary and offers to reboot.
   Everything is asked at the start, so you can walk away while it works. Everything takes
   about 15-30 minutes.

   The menus use Ubuntu's colors: orange and warm gray on black.

### Kernel choice

Choose **System** or run `bash setup.sh system`. Pick one kernel before confirming setup.
Press Enter for CachyOS standard. Runs without a terminal also use that default.

| Choice | Package | When to use it |
|---|---|---|
| 1. Fedora stock | `kernel` | Fedora’s usual update cycle and broad driver compatibility. |
| 2. CachyOS standard | `kernel-cachyos` | Everyday desktop use and gaming with the BORE scheduler. |
| 3. CachyOS LTS | `kernel-cachyos-lts` | A long-term support branch with BORE and fewer major version changes. |
| 4. CachyOS RT-BORE | `kernel-cachyos-rt` | Real-time preemption for timing-sensitive work such as live audio. Some external drivers may fail to build. |

The [CachyOS Fedora packages](https://github.com/CachyOS/copr-linux-cachyos) require
x86-64-v3 for standard and RT-BORE, or x86-64-v2 for LTS. Setup installs matching
development files and checks for the NVIDIA module on NVIDIA systems. Keep the Fedora
boot entry available for recovery. Rerun System to change the preferred kernel.
This also reruns the system updates, drivers and tuning.

### Running individual parts

You can also run one part at a time:

| Command | What it does |
|---|---|
| `bash setup.sh` | choose what to set up (terminal menus), then run it |
| `bash setup.sh system` | updates, drivers, kernel and tuning |
| `bash setup.sh apps` | pick and install apps (`apps vlc spotify ...` installs those straight away) |
| `bash setup.sh desktop` | theme, cursor, wallpaper and taskbars |
| `bash setup.sh taskbar` | only the taskbars (run again after adding a monitor) |
| `bash setup.sh session` | only choose what starts at login: X11 or Wayland (`session x11` / `session wayland` skips the question) |

When it isn't run from a terminal, it asks nothing and installs the apps that are ticked by
default in `apps.sh` and not installed yet.

### NVIDIA 620 and multiple monitors

With two or more monitors connected, `system` and `session wayland` check for an installed
NVIDIA 620 module that supports the [flip timeout workaround](https://github.com/NVIDIA/open-gpu-kernel-modules/issues/1553).
Setup uses sudo to add `nvidia_modeset.opportunistic_flip_sync=0` to all kernel boot entries.
This also affects X11 and stays in place after driver upgrades. To apply it on an existing
installation, run `bash setup.sh session wayland` with both displays connected and reboot.
Check that `cat /sys/module/nvidia_modeset/parameters/opportunistic_flip_sync` prints `N`.

To undo the workaround, run
`sudo grubby --update-kernel=ALL --remove-args="nvidia_modeset.opportunistic_flip_sync"`
and reboot.

### When the desktop is broken

Everything is asked in the terminal, so the script also works without a desktop, for example
to reinstall the NVIDIA driver or kernel, or to switch between X11 and Wayland when one of them
no longer starts:

1. On the login screen (or a black screen), press **Ctrl+Alt+F3** and log in.
2. `cd fedora-setup` (wherever you put it), then `bash setup.sh`, or for example
   `bash setup.sh session x11` or `bash setup.sh system`.
3. `sudo reboot`, or press **Ctrl+Alt+F1** / **F2** to go back to the login screen.

System, apps and login session work from there. Desktop and taskbars need Cinnamon running,
so they are left out of the menu.

It is safe to run again: nothing gets added twice.

## Adding an app

All apps are in [`apps.sh`](apps.sh). Adding one is one line in its `catalog` list:

```bash
#   ID         GROUP        DEFAULT  "Name"            "What it is"                  HOW      WHAT
app obs        Media        on   "OBS Studio"          "Screen recording and streaming" flatpak com.obsproject.Studio
app htop       Tools        off  "htop"                "See what uses the CPU"       dnf      htop
app myapp      Creative     on   "My App"              "Something from GitHub"       github   owner/repo package-name
```

| HOW | WHAT | Installs |
|---|---|---|
| `dnf` | packages | from Fedora or RPM Fusion |
| `repo` | a `.repo` file URL, then packages | adds that repository, then installs from it |
| `flatpak` | the Flathub ID | from Flathub |
| `github` | `owner/repo` and the package name inside the `.rpm` | the newest x86_64 `.rpm` of that project's GitHub releases, checked against the SHA-256 GitHub keeps for it |
| `run` | a function name (and arguments) | your own install function in `apps.sh`; the Blender, Go, .NET and VS Code ones are examples |

`GROUP` is the category the app is listed under (categories appear in the order they first
appear in `apps.sh`, so a new name makes a new category). It also decides the start-menu section
(Games, Internet, Media, Creative, Development, Office, Tools or System; other names, like AI,
leave the app where it puts itself). `DEFAULT` is `on`
(ticked when the list opens) or `off`. The new app appears in the list the next
time you run `bash setup.sh` or `bash setup.sh apps`.

## X11 or Wayland

`bash setup.sh` and `bash setup.sh desktop` ask at the start which session to log in to.
When the script isn't run from a terminal, it keeps the one already set. You can also switch
any time on the login screen.

- **X11** (recommended): everything above works.
- **Wayland**: newer. The NVIDIA driver supports it, and the Print-key screenshot and the
  shake-to-grow cursor work there. Not working there yet: PowerMizer "Prefer Maximum
  Performance" (the GPU minimum clock still works).

## BIOS settings worth changing

Linux can't change these. Names differ per motherboard brand.

- **RAM profile:** XMP / EXPO / DOCP / A-XMP → Profile 1. Without it RAM often runs at 2133 MT/s.
- **CPU clock control:** AMD Cool'n'Quiet = Enabled, and under AMD CBS → NBIO Common Options →
  SMU Common Options: CPPC = Enabled, CPPC Preferred Cores = Enabled. This lets Linux use `amd-pstate`.
- **Resizable BAR:** Above 4G Decoding = Enabled, Re-Size BAR Support = Enabled/Auto.

## Check after the reboot

```bash
uname -r                                                    # check the running kernel version
nvidia-smi                                                  # shows your GPU
cat /sys/devices/system/cpu/cpufreq/policy0/scaling_driver  # amd-pstate-epp is best
```

In Steam, per game: Properties → Launch Options → `gamemoderun %command%`
