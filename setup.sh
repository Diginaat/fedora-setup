#!/usr/bin/env bash
# ==========================================================================================
#  pc-setup/setup.sh  -  copy this PC's setup to another PC with an AMD Ryzen CPU + NVIDIA GPU
#
#  Made from: Ryzen 5 3600 + RTX 3060, Fedora 45 Cinnamon (X11), CachyOS kernel.
#  Works with any number of monitors: every monitor gets its own taskbar.
#
#  WHAT IT SETS UP
#    system : Fedora updates, RPM Fusion, NVIDIA driver (+CUDA, +32-bit libs for Steam),
#             CachyOS kernel (the Fedora kernel stays in the boot menu as a fallback),
#             kernel options, memory/disk/CPU/GPU tuning, "Performance" power profile,
#             Steam, Lutris, Discord, Brave, GameMode, MangoHud, Claude Code
#    desktop: Mint-Y-Dark-Orange theme, Mint-Y-Yaru icons, Bibata cursor with drop shadow, shake-to-grow
#             cursor (grows up to 8x, sharp), Num Lock on, no event sounds, power button = shut down,
#             a taskbar on EVERY monitor, each showing the apps from all monitors,
#             Flameshot on Print: select any area -> copied to clipboard AND saved
#
#  HOW TO USE
#    0. In the BIOS: turn Secure Boot OFF (the CachyOS kernel and NVIDIA driver are unsigned).
#    1. Install Fedora Cinnamon, log in, and plug in ALL your monitors.
#    2. Get this folder onto the new PC (keep files/ next to setup.sh), e.g.:
#         sudo dnf install -y git
#         git clone https://github.com/Diginaat/Fedora-Cinnamon-Setup.git
#         cd Fedora-Cinnamon-Setup
#    3. In that folder, run as your normal user (NOT with sudo):
#         bash setup.sh            everything (15-30 min), then reboot
#         bash setup.sh system     only drivers, kernel, tuning and apps
#         bash setup.sh desktop    only theme, cursor and taskbars
#         bash setup.sh taskbar    only the taskbars (run again after adding a monitor)
#  Safe to run again: nothing gets added twice.
# ==========================================================================================
set -uo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
FILES=$HERE/files
MODE=${1:-all}

# Same markers as ~/optimize-performance.sh, so both scripts manage the same block.
MARK_BEGIN="# >>> optimize-performance.sh >>>"
MARK_END="# <<< optimize-performance.sh <<<"

WARNINGS=()
STEP=0
ok()   { echo "  OK    $*"; }
warn() { echo "  WARN  $*"; WARNINGS+=("$*"); }
die()  { echo; echo "  ERROR $*"; exit 1; }
step() { STEP=$((STEP + 1)); echo; echo "== $STEP. $* =="; }

if [[ $EUID -eq 0 ]]; then
  echo "Run this as your normal user, not with sudo (it asks for your password itself)."; exit 1
fi
case $MODE in all|system|desktop|taskbar) ;; *) sed -n '2,31p' "${BASH_SOURCE[0]}"; exit 1 ;; esac
. /etc/os-release
[[ ${ID:-} == fedora ]] || die "This script is made for Fedora (this is: ${PRETTY_NAME:-unknown})."

HAVE_NVIDIA=false
lspci -nn 2>/dev/null | grep -qE '\[030[02]\]: NVIDIA' && HAVE_NVIDIA=true
IN_CINNAMON=false
[[ ${XDG_CURRENT_DESKTOP:-} == *Cinnamon* && -n ${DISPLAY:-} ]] && IN_CINNAMON=true
CACHY=true

SUDO_STARTED=false
need_sudo() {
  $SUDO_STARTED && return
  sudo -v || die "your password is needed for this part."
  ( while kill -0 $$ 2>/dev/null; do sudo -n true 2>/dev/null; sleep 50; done ) &>/dev/null &
  SUDO_STARTED=true
}

# Versions like 7.3.5-2.cachyos1.fc45.x86_64 of every installed Fedora / CachyOS kernel
installed_kernels() {
  rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' kernel-core kernel-cachyos-core 2>/dev/null | grep -v 'not installed'
}
newest_cachyos() {
  rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' kernel-cachyos-core 2>/dev/null | grep -v 'not installed' | sort -V | tail -1
}
# After a kernel install, akmods builds the NVIDIA driver in the background; wait for it.
wait_akmods() {
  local n=0
  while systemctl list-units --no-legend --plain 'akmods@*' 2>/dev/null | grep -q activating; do
    (( n++ % 6 == 0 )) && echo "  ...   waiting for the background NVIDIA driver build"
    sleep 10
  done
}
# gsettings set, but skip (with a warning) keys this Cinnamon version does not have
gset() {
  if gsettings writable "$1" "$2" &>/dev/null; then gsettings set "$@"; else warn "setting $1 $2 does not exist here"; fi
}

# ==========================================================================================
system_setup() {
  need_sudo

  step "Checks"
  if command -v mokutil &>/dev/null && mokutil --sb-state 2>/dev/null | grep -q 'SecureBoot enabled'; then
    die "Secure Boot is ON. Turn it off in the BIOS first (the CachyOS kernel and the NVIDIA
       driver are not signed, so they would not load), then run this script again."
  fi
  ok "Secure Boot is off"
  if grep -q AuthenticAMD /proc/cpuinfo; then
    ok "CPU: $(lscpu | sed -n 's/^Model name: *//p')"
  else
    warn "this is not an AMD CPU; the AMD-specific parts simply do nothing here"
  fi
  if $HAVE_NVIDIA; then
    ok "GPU: $(lspci -nn | grep -E '\[030[02]\]: NVIDIA' | head -1 | sed 's/^.*NVIDIA Corporation //')"
  else
    warn "no NVIDIA GPU found: skipped the NVIDIA driver and NVIDIA tweaks"
  fi
  if /lib64/ld-linux-x86-64.so.2 --help 2>/dev/null | grep -q 'x86-64-v3 (supported'; then
    ok "CPU supports x86-64-v3 (needed by the CachyOS kernel)"
  else
    CACHY=false; warn "CPU does not support x86-64-v3: stayed on the Fedora kernel"
  fi

  step "Update Fedora (can take a while)"
  sudo dnf -y upgrade --refresh || die "the update failed. Check the internet connection and run this again."
  ok "up to date"

  step "Software sources: RPM Fusion, CachyOS kernel, Brave"
  local fv; fv=$(rpm -E %fedora)
  if ! rpm -q rpmfusion-free-release rpmfusion-nonfree-release &>/dev/null; then
    sudo dnf -y install \
      "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-$fv.noarch.rpm" \
      "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-$fv.noarch.rpm" \
      || die "could not add RPM Fusion"
  fi
  ok "RPM Fusion (free + nonfree)"
  if $CACHY; then
    dnf copr --help &>/dev/null || sudo dnf -y install dnf5-plugins &>/dev/null
    if sudo dnf -y copr enable bieszczaders/kernel-cachyos &>/dev/null; then
      ok "COPR bieszczaders/kernel-cachyos"
    else
      CACHY=false; warn "could not add the CachyOS kernel COPR: stayed on the Fedora kernel"
    fi
  fi
  if [[ -f /etc/yum.repos.d/brave-browser.repo ]] || sudo dnf config-manager addrepo \
       --from-repofile=https://brave-browser-rpm-release.s3.brave.com/brave-browser.repo &>/dev/null; then
    ok "Brave"
  else
    warn "could not add the Brave repository"
  fi

  step "Apps and tools"
  local apps=(rpmfusion-free-appstream-data rpmfusion-nonfree-appstream-data
              steam lutris discord gamemode mangohud brave-origin flameshot
              tuned tuned-ppd mint-y-theme mint-y-icons python3-gobject python3-cairo librsvg2 libXfixes)
  sudo dnf -y install --skip-unavailable "${apps[@]}" || warn "some apps failed to install"
  local p
  for p in steam lutris discord gamemode mangohud brave-origin; do
    if rpm -q "$p" &>/dev/null; then ok "$p"; else warn "$p is not installed"; fi
  done
  if command -v claude &>/dev/null || [[ -x ~/.local/bin/claude ]]; then
    ok "Claude Code"
  elif curl -fsSL https://claude.ai/install.sh | bash &>/dev/null; then
    ok "Claude Code"
  else
    warn "Claude Code failed to install"
  fi

  if $HAVE_NVIDIA; then
    step "NVIDIA driver (RPM Fusion)"
    sudo dnf -y install akmod-nvidia xorg-x11-drv-nvidia-cuda xorg-x11-drv-nvidia-libs.i686 \
      || die "the NVIDIA driver failed to install"
    ok "akmod-nvidia, CUDA, 32-bit libraries"
  fi

  if $CACHY; then
    step "CachyOS kernel"
    if sudo dnf -y install kernel-cachyos kernel-cachyos-devel-matched; then
      ok "$(newest_cachyos)"
      # The CachyOS COPR asks for this on SELinux systems (same as the original PC).
      sudo setsebool -P domain_kernel_load_modules on && ok "SELinux: domain_kernel_load_modules on"
    else
      CACHY=false; warn "the CachyOS kernel failed to install: stayed on the Fedora kernel"
    fi
  fi

  if $HAVE_NVIDIA; then
    step "Build the NVIDIA driver for every kernel (a few minutes each)"
    wait_akmods
    local k
    for k in $(installed_kernels); do
      [[ -d /usr/src/kernels/$k ]] || continue     # old kernel without build files: not needed
      if ! modinfo -k "$k" nvidia &>/dev/null; then
        echo "  ...   building for $k"
        sudo akmods --kernels "$k" &>/dev/null
      fi
      if modinfo -k "$k" nvidia &>/dev/null; then
        ok "$k"
      else
        warn "the NVIDIA driver did NOT build for $k (log: /var/cache/akmods/nvidia/)"
      fi
    done
  fi

  if $CACHY; then
    step "Boot the CachyOS kernel by default"
    local ck; ck=$(newest_cachyos)
    if $HAVE_NVIDIA && ! modinfo -k "$ck" nvidia &>/dev/null; then
      warn "kept the Fedora kernel as default: the NVIDIA driver did not build for CachyOS $ck"
    else
      # Fedora makes every newly installed kernel the default, so a Fedora kernel update would
      # quietly switch back to the stock kernel. This hook runs after that and re-picks CachyOS.
      sudo tee /etc/kernel/install.d/99-prefer-cachyos.install >/dev/null <<'EOF'
#!/usr/bin/bash
# Managed by pc-setup/setup.sh: keep the newest CachyOS kernel as the default boot entry.
[[ $1 == add || $1 == remove ]] || exit 0
newest=$(ls -1 /boot/vmlinuz-*cachyos* 2>/dev/null | sort -V | tail -1)
[[ -n $newest ]] && grubby --set-default "$newest" >/dev/null 2>&1
exit 0
EOF
      sudo chmod 755 /etc/kernel/install.d/99-prefer-cachyos.install
      sudo grubby --set-default "/boot/vmlinuz-$ck" >/dev/null \
        && ok "default: $ck (the Fedora kernel is still in the boot menu)"
    fi
  fi

  step "Kernel options (active after reboot)"
  # zswap.enabled=0 -> swap is zram (compressed RAM) already; avoid compressing twice
  # nmi_watchdog=0  -> debug watchdog; frees a CPU perf counter and some interrupts
  sudo grubby --update-kernel=ALL --args="zswap.enabled=0 nmi_watchdog=0" && ok "zswap.enabled=0 nmi_watchdog=0"
  if [[ -f /etc/kernel/cmdline ]] && ! grep -q zswap.enabled=0 /etc/kernel/cmdline; then
    sudo sed -i 's/$/ zswap.enabled=0 nmi_watchdog=0/' /etc/kernel/cmdline
  fi
  if ! grep -q zswap.enabled=0 /etc/default/grub; then
    sudo sed -i 's/^\(GRUB_CMDLINE_LINUX="[^"]*\)"/\1 zswap.enabled=0 nmi_watchdog=0"/' /etc/default/grub
  fi
  ok "future kernels get them too"

  step "Turn off services that do nothing on a gaming desktop"
  local s
  for s in intel_lpmd nvidia-powerd stratisd ModemManager iscsi-onboot iscsi-starter \
           mdmonitor lvm2-monitor livesys livesys-late \
           qemu-guest-agent vboxservice vmtoolsd vgauthd NetworkManager-wait-online; do
    if systemctl list-unit-files "$s.service" --no-legend 2>/dev/null | grep -q .; then
      sudo systemctl disable --now "$s.service" &>/dev/null && ok "disabled $s"
    fi
  done

  step "Memory tuning"
  sudo tee /etc/sysctl.d/90-performance.conf >/dev/null <<'EOF'
# Managed by pc-setup/setup.sh (same as ~/optimize-performance.sh)
# Cap unwritten data. tuned's dirty_ratio=40 allows many GB -> long freezes on USB/slow drives.
vm.dirty_bytes = 268435456
vm.dirty_background_bytes = 67108864
# Swap here is zram (compressed RAM), so swapping is cheap. tuned's swappiness=10 is meant for disk swap.
vm.swappiness = 100
# Keep directory/inode cache longer: snappier file manager, app and game launches (CachyOS default).
vm.vfs_cache_pressure = 50
EOF
  sudo sysctl --system >/dev/null && ok "applied"

  step "CPU frequency driver fallback"
  # If CPPC is off in the BIOS, amd-pstate cannot load and Linux gets no CPU clock control.
  # This loads acpi-cpufreq at boot, but ONLY when no driver is active (steps aside once amd-pstate works).
  sudo tee /etc/systemd/system/cpufreq-fallback.service >/dev/null <<'EOF'
# Managed by pc-setup/setup.sh
[Unit]
Description=Load acpi-cpufreq when no CPU frequency driver is active (BIOS CPPC off)
ConditionPathExists=!/sys/devices/system/cpu/cpufreq/policy0
Before=tuned.service

[Service]
Type=oneshot
ExecStart=-/usr/sbin/modprobe acpi_cpufreq

[Install]
WantedBy=multi-user.target
EOF
  sudo systemctl daemon-reload
  sudo systemctl enable cpufreq-fallback.service &>/dev/null
  [[ -e /sys/devices/system/cpu/cpufreq/policy0 ]] || sudo modprobe acpi_cpufreq 2>/dev/null
  local drv; drv=$(cat /sys/devices/system/cpu/cpufreq/policy0/scaling_driver 2>/dev/null || true)
  case "$drv" in
    amd-pstate*)  ok "best driver active: $drv" ;;
    acpi-cpufreq) ok "fallback driver active: acpi-cpufreq (enable CPPC in the BIOS for amd-pstate)" ;;
    *)            warn "the BIOS gives Linux no CPU clock control: enable Cool'n'Quiet + CPPC in the BIOS" ;;
  esac

  step "NVMe disk scheduler: kyber"
  # kyber keeps reads responsive while big writes run (e.g. a Steam download while playing).
  sudo tee /etc/udev/rules.d/61-nvme-scheduler.rules >/dev/null <<'EOF'
# Managed by pc-setup/setup.sh
ACTION=="add|change", KERNEL=="nvme[0-9]*n[0-9]*", ENV{DEVTYPE}=="disk", ATTR{queue/scheduler}="kyber"
EOF
  sudo udevadm control --reload
  local q
  for q in /sys/block/nvme*/queue/scheduler; do
    [[ -e $q ]] || continue
    grep -qw kyber "$q" && echo kyber | sudo tee "$q" >/dev/null
    ok "${q#/sys/block/}: $(cat "$q")"
  done

  step "Btrfs: noatime (no disk write every time a file is read)"
  if awk '!/^[[:space:]]*#/ && $3=="btrfs" && $4 !~ /(^|,)noatime(,|$)/ {f=1} END{exit !f}' /etc/fstab; then
    local tmp; tmp=$(mktemp)
    awk 'BEGIN{OFS="\t"} !/^[[:space:]]*#/ && $3=="btrfs" && $4 !~ /(^|,)noatime(,|$)/ {$4=$4",noatime"} {print}' /etc/fstab > "$tmp"
    if sudo findmnt --verify --tab-file "$tmp" &>/dev/null; then
      sudo cp -a /etc/fstab /etc/fstab.before-pc-setup
      sudo tee /etc/fstab < "$tmp" >/dev/null       # same file, so the SELinux label is kept
      sudo systemctl daemon-reload
      local m
      for m in $(awk '!/^[[:space:]]*#/ && $3=="btrfs" {print $2}' /etc/fstab); do
        sudo mount -o remount,noatime "$m" 2>/dev/null
      done
      ok "added (backup: /etc/fstab.before-pc-setup)"
    else
      warn "the new /etc/fstab failed verification, left unchanged"
    fi
    rm -f "$tmp"
  else
    ok "already set (or no btrfs)"
  fi

  if $HAVE_NVIDIA; then
    step "NVIDIA tweaks"
    sudo sed -i "/^$MARK_BEGIN\$/,/^$MARK_END\$/d" /etc/environment
    sudo tee -a /etc/environment >/dev/null <<EOF
$MARK_BEGIN
# Smoother Cinnamon window dragging: the driver sleeps instead of busy-spinning,
# and the compositor never queues frames ahead (less lag). Affects OpenGL only, not Vulkan/DXVK games.
__GL_YIELD=USLEEP
__GL_MaxFramesAllowed=1
# 12 GB shader cache that the driver never prunes -> far less shader-compile stutter in games
__GL_SHADER_DISK_CACHE_SIZE=12000000000
__GL_SHADER_DISK_CACHE_SKIP_CLEANUP=1
$MARK_END
EOF
    ok "driver settings in /etc/environment"
    # Keep the GPU clock at 1000 MHz or more so the desktop never stutters while it ramps up.
    # The top clock is read from the GPU at boot, so this fits any NVIDIA card.
    sudo tee /etc/systemd/system/nvidia-min-clock.service >/dev/null <<'EOF'
# Managed by pc-setup/setup.sh
[Unit]
Description=Keep NVIDIA GPU clock up for a smooth desktop
After=multi-user.target

[Service]
Type=oneshot
ExecStart=/usr/bin/bash -c 'max=$$(nvidia-smi -i 0 --query-gpu=clocks.max.graphics --format=csv,noheader,nounits); exec nvidia-smi -lgc 1000,$${max:-3000}'
ExecStop=/usr/bin/nvidia-smi -rgc
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF
    sudo systemctl daemon-reload
    sudo systemctl enable nvidia-min-clock.service &>/dev/null
    nvidia-smi &>/dev/null && sudo systemctl restart nvidia-min-clock.service &>/dev/null
    ok "GPU minimum clock service (starts at every boot)"
  fi

  step "Power profile: Performance"
  sudo systemctl enable --now tuned.service tuned-ppd.service &>/dev/null
  gdbus call --system --dest net.hadess.PowerProfiles --object-path /net/hadess/PowerProfiles \
    --method org.freedesktop.DBus.Properties.Set net.hadess.PowerProfiles ActiveProfile "<'performance'>" &>/dev/null
  sleep 2
  tuned-adm active 2>/dev/null | grep -q throughput-performance || sudo tuned-adm profile throughput-performance
  if tuned-adm active 2>/dev/null | grep -q throughput-performance; then ok "throughput-performance"; else warn "could not set the Performance profile"; fi
}

# ==========================================================================================
desktop_setup() {
  step "Desktop: theme, icons, sounds"
  if ! rpm -q mint-y-theme mint-y-icons python3-gobject python3-cairo librsvg2 libXfixes flameshot &>/dev/null; then
    need_sudo
    sudo dnf -y install mint-y-theme mint-y-icons python3-gobject python3-cairo librsvg2 libXfixes flameshot &>/dev/null
  fi
  gset org.cinnamon.theme name 'Mint-Y-Dark-Orange'
  gset org.cinnamon.desktop.interface gtk-theme 'Mint-Y-Dark-Orange'
  gset org.cinnamon.desktop.interface icon-theme 'Mint-Y-Yaru'
  gset org.gnome.desktop.interface gtk-theme 'Mint-Y-Dark-Orange'
  gset org.gnome.desktop.interface icon-theme 'Mint-Y-Yaru'
  gset org.x.apps.portal color-scheme 'prefer-dark'
  gset org.cinnamon.desktop.peripherals.keyboard numlock-state true
  gset org.cinnamon.desktop.sound event-sounds false
  gset org.cinnamon.settings-daemon.plugins.power button-power 'shutdown'
  # Fullscreen games skip the compositor: less input lag, more FPS
  gset org.cinnamon.muffin unredirect-fullscreen-windows true
  ok "Mint-Y-Dark-Orange, Mint-Y-Yaru icons, dark apps, Num Lock on, no event sounds"

  step "Mouse: Bibata cursor with drop shadow + shake to find the pointer"
  mkdir -p ~/.local/share/icons ~/.icons/default
  # Bibata cursor theme (GPL-3.0, github.com/ful1e5/Bibata_Cursor), official v2.0.7 release.
  # Uses files/Bibata-Modern-Classic.tar.xz if you put one there (offline install), else downloads it.
  local bibata=$FILES/Bibata-Modern-Classic.tar.xz tmpdir=""
  local bibata_url=https://github.com/ful1e5/Bibata_Cursor/releases/download/v2.0.7/Bibata-Modern-Classic.tar.xz
  local bibata_sha=7d3495864e5bbef02f5e77de760b2905903b63c71495a78ef6306d19a3b556d8
  if [[ ! -f $bibata ]]; then
    tmpdir=$(mktemp -d); bibata=$tmpdir/Bibata-Modern-Classic.tar.xz
    curl -fsSL -o "$bibata" "$bibata_url" || rm -f "$bibata"
  fi
  if [[ -f $bibata ]] && ! echo "$bibata_sha  $bibata" | sha256sum -c --quiet &>/dev/null; then
    warn "the Bibata cursor download has the wrong checksum: not installed"; rm -f "$bibata"
  fi
  if [[ -f $bibata ]]; then
    tar -xJf "$bibata" -C ~/.local/share/icons
    [[ -e ~/.icons/Bibata-Modern-Classic ]] || ln -s ~/.local/share/icons/Bibata-Modern-Classic ~/.icons/Bibata-Modern-Classic
    ok "Bibata-Modern-Classic cursor theme"
  else
    warn "could not get the Bibata cursor theme (internet?)"
  fi
  [[ -n $tmpdir ]] && rm -rf "$tmpdir"

  # The same cursors with a soft drop shadow (right and below), plus vector drawings so the
  # shaken cursor stays sharp at 8x. Built from the official Bibata v2.0.7 source (GPL-3.0).
  local cursor_theme=Bibata-Modern-Classic srcdir
  local src_url=https://github.com/ful1e5/Bibata_Cursor/archive/refs/tags/v2.0.7.tar.gz
  local src_sha=1f21e5cade53d668476f973bd8ec827882a0e32c38e0e766abf007f8b3b46313
  local shadow=~/.local/share/icons/Bibata-Modern-Classic-Shadow
  if [[ ! -f $shadow/index.theme || ! -f ~/.local/share/cursor-shake/Bibata-Modern-Classic-Shadow/hotspots.json ]]; then
    srcdir=$(mktemp -d)
    curl -fsSL -o "$srcdir/src.tar.gz" "$src_url" \
      && echo "$src_sha  $srcdir/src.tar.gz" | sha256sum -c --quiet &>/dev/null \
      && python3 -I "$FILES/make-bibata-cursors.py" "$srcdir/src.tar.gz" ~/.local/share/icons ~/.local/share/cursor-shake >/dev/null
    rm -rf "$srcdir"
  fi
  if [[ -f $shadow/index.theme ]]; then
    cursor_theme=Bibata-Modern-Classic-Shadow
    [[ -e ~/.icons/$cursor_theme ]] || ln -s "$shadow" ~/.icons/$cursor_theme
    ok "drop shadow (right and below) and sharp big-cursor drawings"
  else
    warn "could not build the drop-shadow cursors: using plain Bibata"
  fi
  if [[ -d ~/.local/share/icons/$cursor_theme ]]; then
    printf '[Icon Theme]\nInherits=%s\n' "$cursor_theme" > ~/.icons/default/index.theme
    gset org.cinnamon.desktop.interface cursor-theme "$cursor_theme"
    gset org.cinnamon.desktop.interface cursor-size 24
    gset org.gnome.desktop.interface cursor-theme "$cursor_theme"
    gset org.gnome.desktop.interface cursor-size 24
    ok "cursor: $cursor_theme, size 24"
  fi

  if [[ -f $FILES/cursor-shake ]]; then
    mkdir -p ~/.local/bin ~/.config/autostart
    install -m 755 "$FILES/cursor-shake" ~/.local/bin/cursor-shake
    [[ -f ~/.config/cursor-shake.conf ]] || cp "$FILES/cursor-shake.conf" ~/.config/cursor-shake.conf
    cat > ~/.config/autostart/cursor-shake.desktop <<EOF
[Desktop Entry]
Type=Application
Name=Shake Cursor
Comment=Enlarge the mouse pointer when you shake it (like KDE Plasma)
Exec=$HOME/.local/bin/cursor-shake
Icon=input-mouse
Terminal=false
NoDisplay=false
X-GNOME-Autostart-enabled=true
X-GNOME-Autostart-Delay=2
EOF
    if $IN_CINNAMON; then  # (re)start it so the installed version runs now
      pkill -f "$HOME/.local/bin/cursor-shake" 2>/dev/null && sleep 1
      setsid "$HOME/.local/bin/cursor-shake" &>/dev/null < /dev/null &
    fi
    ok "shake-cursor installed (starts at every login, settings: ~/.config/cursor-shake.conf)"
  else
    warn "files/cursor-shake is missing: shake-cursor skipped"
  fi

  step "Screenshots: Flameshot on Print (select an area: it is copied AND saved)"
  if command -v flameshot &>/dev/null; then
    mkdir -p ~/Pictures/Screenshots ~/.config/flameshot ~/.config/autostart
    # Settings checked with "flameshot config --check". autoCloseIdleDaemon=false keeps the tray
    # app running, which keeps the screenshot on the clipboard after the capture closes.
    if [[ ! -f ~/.config/flameshot/flameshot.ini ]]; then
      cat > ~/.config/flameshot/flameshot.ini <<EOF
[General]
savePath=$HOME/Pictures/Screenshots
savePathFixed=true
filenamePattern=%F_%H-%M-%S
showHelp=false
showStartupLaunchMessage=false
showDesktopNotification=true
startupLaunch=true
autoCloseIdleDaemon=false
uiColor=#ffd29a
contrastUiColor=#c79057
contrastOpacity=188
EOF
    fi
    cat > ~/.config/autostart/Flameshot.desktop <<'EOF'
[Desktop Entry]
Name=flameshot
Icon=flameshot
Exec=flameshot
Terminal=false
Type=Application
X-GNOME-Autostart-enabled=true
EOF
    # Print: select any area on any monitor. Cinnamon's own full-screen shortcut on Print
    # steps aside; Shift+Print stays Cinnamon's "save an area" (its default).
    # Reuses an existing Flameshot shortcut slot when run again.
    local kb=org.cinnamon.desktop.keybindings list slot="" c i=0
    list=$(gsettings get $kb custom-list)
    for c in $(grep -o 'custom[0-9]*' <<< "$list"); do
      gsettings get "$kb.custom-keybinding:/org/cinnamon/desktop/keybindings/custom-keybindings/$c/" command \
        | grep -q 'flameshot gui' && slot=$c
    done
    if [[ -z $slot ]]; then
      while grep -q "'custom$i'" <<< "$list"; do i=$((i + 1)); done
      slot=custom$i
    fi
    local path="$kb.custom-keybinding:/org/cinnamon/desktop/keybindings/custom-keybindings/$slot/"
    gsettings set $kb.media-keys screenshot "[]"
    gsettings reset $kb.media-keys area-screenshot
    gsettings set "$path" name 'Flameshot: select area (copy + save)'
    gsettings set "$path" command "flameshot gui --clipboard --path $HOME/Pictures/Screenshots --accept-on-select"
    gsettings set "$path" binding "['Print']"
    if ! grep -q "'$slot'" <<< "$list"; then
      if [[ $list == *"[]"* ]]; then list="['$slot']"; else list="${list%]}, '$slot']"; fi
      gsettings set $kb custom-list "$list"
    fi
    if $IN_CINNAMON && ! pgrep -x flameshot >/dev/null; then
      setsid flameshot &>/dev/null < /dev/null &
    fi
    ok "Print: select an area -> copied to the clipboard and saved in ~/Pictures/Screenshots"
  else
    warn "Flameshot is not installed: screenshot shortcut skipped"
  fi

  step "Start at login"
  mkdir -p ~/.config/autostart
  if $HAVE_NVIDIA; then
    # Adaptive mode lets the GPU idle at low clocks; ramping up shows as stutter. Costs ~10-20 W at idle.
    cat > ~/.config/autostart/nvidia-max-performance.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=NVIDIA: Prefer Maximum Performance
Comment=Keeps GPU clocks up so the desktop never stutters (added by pc-setup/setup.sh)
Exec=nvidia-settings -a [gpu:0]/GPUPowerMizerMode=1
X-GNOME-Autostart-enabled=true
EOF
    nvidia-settings -a '[gpu:0]/GPUPowerMizerMode=1' &>/dev/null
    ok "NVIDIA PowerMizer: Prefer Maximum Performance"
  fi
  if [[ -f /usr/share/applications/steam.desktop ]]; then
    [[ -f ~/.config/autostart/steam.desktop ]] || cp /usr/share/applications/steam.desktop ~/.config/autostart/
    ok "Steam"
  fi
}

# ==========================================================================================
taskbar_setup() {
  step "Taskbars: one on every monitor, each showing the apps from all monitors"

  # Ask Cinnamon how many monitors there are and which one is the main (primary) one
  local re='"([0-9]+),([0-9]+)"' out primary count
  out=$(gdbus call --session --dest org.Cinnamon --object-path /org/Cinnamon --method org.Cinnamon.Eval \
        'Main.layoutManager.primaryIndex + "," + Main.layoutManager.monitors.length' 2>/dev/null)
  if [[ $out =~ $re ]]; then
    primary=${BASH_REMATCH[1]}; count=${BASH_REMATCH[2]}
  else
    primary=0; count=$(xrandr --listmonitors 2>/dev/null | awk 'NR==1{print $2}'); count=${count:-1}
  fi
  ok "$count monitor(s); the main one is monitor $((primary + 1))"

  # Main monitor: the full taskbar. Other monitors: menu, show desktop, window list, clock.
  local main_left=(menu show-desktop grouped-window-list)
  local main_right=(keyboard systray xapp-status notifications printers removable-drives
                    network nightlight power calendar sound)
  local other_left=(menu show-desktop grouped-window-list)
  local other_right=(calendar)

  local panels=() heights=() autohide=() delays=() icon=() symbolic=() text=() applets=() gwl=()
  local pid=0 aid=0 mon order=("$primary")
  for ((mon = 0; mon < count; mon++)); do (( mon == primary )) || order+=("$mon"); done

  add_zone() {  # panel-id zone applet...  (fills applets/gwl/aid of taskbar_setup)
    local p=$1 z=$2 i=0 a; shift 2
    for a in "$@"; do
      [[ -d /usr/share/cinnamon/applets/$a@cinnamon.org ]] || continue
      applets+=("'panel$p:$z:$i:$a@cinnamon.org:$aid'")
      [[ $a == grouped-window-list ]] && gwl+=("$aid")
      i=$((i + 1)); aid=$((aid + 1))
    done
  }
  for mon in "${order[@]}"; do
    pid=$((pid + 1))
    panels+=("'$pid:$mon:bottom'"); heights+=("'$pid:32'"); autohide+=("'$pid:false'"); delays+=("'$pid:0'")
    icon+=("{\"panelId\": $pid, \"left\": 0, \"center\": 0, \"right\": 24}")
    symbolic+=("{\"panelId\": $pid, \"left\": 28, \"center\": 28, \"right\": 16}")
    text+=("{\"panelId\": $pid, \"left\": 0.0, \"center\": 0.0, \"right\": 0.0}")
    if (( pid == 1 )); then
      add_zone "$pid" left "${main_left[@]}"; add_zone "$pid" right "${main_right[@]}"
    else
      add_zone "$pid" left "${other_left[@]}"; add_zone "$pid" right "${other_right[@]}"
    fi
  done

  join() { local IFS=,; echo "$*"; }
  gsettings set org.cinnamon panels-height "[$(join "${heights[@]}")]"
  gsettings set org.cinnamon panels-autohide "[$(join "${autohide[@]}")]"
  gsettings set org.cinnamon panels-show-delay "[$(join "${delays[@]}")]"
  gsettings set org.cinnamon panels-hide-delay "[$(join "${delays[@]}")]"
  gsettings set org.cinnamon panel-zone-icon-sizes "[$(join "${icon[@]}")]"
  gsettings set org.cinnamon panel-zone-symbolic-icon-sizes "[$(join "${symbolic[@]}")]"
  gsettings set org.cinnamon panel-zone-text-sizes "[$(join "${text[@]}")]"
  gsettings set org.cinnamon enabled-applets "[$(join "${applets[@]}")]"
  gsettings set org.cinnamon next-applet-id "$aid"
  gsettings set org.cinnamon panels-enabled "[$(join "${panels[@]}")]"
  ok "$pid taskbar(s) at the bottom"

  # Window lists: show apps from all monitors, same pinned apps on every taskbar.
  # Cinnamon writes each window list's settings file when it first loads it, so wait for those.
  local dir=~/.config/cinnamon/spices/grouped-window-list@cinnamon.org n=0 id
  for id in "${gwl[@]}"; do
    while [[ ! -s $dir/$id.json ]] && (( n < 40 )); do sleep 0.5; n=$((n + 1)); done
  done
  sleep 1
  python3 - "$dir" "${gwl[@]}" <<'PY'
import json, os, sys
d, ids = sys.argv[1], sys.argv[2:]
schema = json.load(open('/usr/share/cinnamon/applets/grouped-window-list@cinnamon.org/settings-schema.json'))
dirs = ['/usr/share/applications', os.path.expanduser('~/.local/share/applications'),
        '/var/lib/flatpak/exports/share/applications']
have = lambda f: any(os.path.exists(os.path.join(x, f)) for x in dirs)
browser = 'com.brave.Origin.desktop' if have('com.brave.Origin.desktop') else 'org.mozilla.firefox.desktop'
pins = [a for a in ['nemo.desktop', browser, 'net.thunderbird.Thunderbird.desktop', 'org.x.velocitty.desktop'] if have(a)]
files = [os.path.join(d, f'{i}.json') for i in ids]
try:
    main = json.load(open(files[0]))['pinned-apps']['value']
    if main != schema['pinned-apps']['default']:
        pins = main                  # you changed the pinned apps yourself: keep yours
except Exception:
    pass
done = 0
for f in files:
    try:
        s = json.load(open(f))
    except Exception:
        print(f'  WARN  {f} was not created; that window list keeps its defaults')
        continue
    if 'window-display-settings' in s:
        s['window-display-settings']['value'] = 2   # "Show windows from other monitors: From all monitors"
    s['pinned-apps']['value'] = pins
    with open(f, 'w') as out:
        json.dump(s, out, indent=4)
    done += 1
print(f'  OK    {done} window list(s) show apps from all monitors; pinned: '
      + ', '.join(p.removesuffix('.desktop') for p in pins))
PY
  if dbus-send --session --print-reply --dest=org.Cinnamon /org/Cinnamon org.Cinnamon.ReloadXlet \
       string:'grouped-window-list@cinnamon.org' string:'APPLET' &>/dev/null; then
    ok "taskbars reloaded"
  else
    warn "could not reload the taskbars: press Alt+F2, type r, press Enter"
  fi
}

# ==========================================================================================
finish() {
  echo
  if (( ${#WARNINGS[@]} )); then
    echo "== Finished with ${#WARNINGS[@]} warning(s): =="
    printf '  - %s\n' "${WARNINGS[@]}"
  else
    echo "== Finished without problems =="
  fi
  [[ $MODE == all || $MODE == system ]] || return 0
  cat <<'EOF'

REBOOT NOW to start the CachyOS kernel and the NVIDIA driver.

IN THE BIOS (Linux cannot change these; the biggest gains on a Ryzen). Names differ per brand:
  - RAM speed: turn on the memory profile: XMP / EXPO / DOCP / A-XMP -> Profile 1.
    (Without it RAM often runs at 2133 MT/s.) If the PC gets unstable, set 3200 by hand.
  - CPU clock control: "AMD Cool'n'Quiet" = Enabled, and under AMD CBS > NBIO Common Options >
    SMU Common Options: CPPC = Enabled, CPPC Preferred Cores = Enabled (lets Linux use amd-pstate).
  - Resizable BAR: "Above 4G Decoding" = Enabled and "Re-Size BAR Support" = Enabled/Auto.
  - Secure Boot: Disabled.

CHECK AFTER THE REBOOT:
  uname -r                                                   -> ends in .cachyos...x86_64
  nvidia-smi                                                 -> shows your GPU
  cat /sys/devices/system/cpu/cpufreq/policy0/scaling_driver -> amd-pstate-epp is best
  udevadm info -e | grep CONFIGURED_SPEED                    -> your RAM's rated speed

New monitor later? In this folder run:  bash setup.sh taskbar
In Steam, per game:  Properties > Launch Options:  gamemoderun %command%
EOF
}

case $MODE in
  all)
    system_setup
    if $IN_CINNAMON; then desktop_setup; taskbar_setup
    else warn "not inside a Cinnamon desktop: desktop and taskbars skipped (log in to Cinnamon, then: bash $0 desktop)"; fi ;;
  system)  system_setup ;;
  desktop|taskbar)
    $IN_CINNAMON || die "run this from a terminal inside the Cinnamon desktop."
    [[ $MODE == desktop ]] && desktop_setup
    taskbar_setup ;;
esac
finish
