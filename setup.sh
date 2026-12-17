#!/usr/bin/env bash
# ==========================================================================================
#  pc-setup/setup.sh  -  copy this PC's setup to another PC with an AMD Ryzen CPU + NVIDIA GPU
#
#  Made from: Ryzen 5 3600 + RTX 3060, Fedora 45 Cinnamon (X11), CachyOS kernel.
#  Works with any number of monitors: every monitor gets its own taskbar.
#
#  WHAT IT SETS UP
#    system : Fedora updates, RPM Fusion, NVIDIA driver (+CUDA, +32-bit libs for Steam),
#             NVIDIA's CUDA toolkit (nvcc ...; the driver stays RPM Fusion's),
#             choice of Fedora or CachyOS (standard, LTS or RT-BORE),
#             kernel options, memory/disk/CPU/GPU tuning, "Performance" power profile
#    apps   : you pick them from a list: Steam, Lutris, Discord, Brave, VLC, Spotify, Blender,
#             ArtCraft Launcher, Krita, Tahoma2D, VS Code, Git + GitHub sign-in, Go, .NET, Docker,
#             Claude Code, Codex, OpenCode, Snapper + Btrfs Assistant ... (picked by category)
#             The list is in apps.sh; adding an app there is one line.
#    desktop: Mint-Y-Dark-Orange theme, Mint-Y-Yaru icons, Bibata cursor with drop shadow, shake-to-grow
#             cursor (grows up to 8x, sharp), Num Lock on, no event sounds, power button = shut down,
#             Alt+click goes to the app (does not drag the window),
#             a taskbar on EVERY monitor, each showing the apps from all monitors,
#             Print key like Windows 11: select any area -> copied to clipboard AND saved,
#             moon-over-the-horizon wallpaper
#
#  HOW TO USE
#    0. In the BIOS: turn Secure Boot OFF (the CachyOS kernel and NVIDIA driver are unsigned).
#    1. Install Fedora Cinnamon, log in, and plug in ALL your monitors.
#    2. Get this folder onto the new PC (keep apps.sh and files/ next to setup.sh), e.g.:
#         sudo dnf install -y git
#         git clone https://github.com/Diginaat/fedora-setup.git
#         cd fedora-setup
#    3. In that folder, run as your normal user (NOT with sudo):
#         bash setup.sh            menus in the terminal to pick what to set up and which apps,
#                                  then it runs (15-30 min for everything); then reboot
#         bash setup.sh system     only drivers, kernel and tuning
#         bash setup.sh apps       only pick and install apps
#                                  (or straight away: bash setup.sh apps vlc spotify ...)
#         bash setup.sh desktop    only theme, cursor, wallpaper and taskbars
#         bash setup.sh taskbar    only the taskbars (run again after adding a monitor)
#         bash setup.sh session    only choose what starts at login: X11 or Wayland
#                                  (or straight away: bash setup.sh session x11 / wayland)
#         All menus are in the terminal, so it also works from a text console when the desktop
#         is broken: press Ctrl+Alt+F3, log in, cd to this folder, run bash setup.sh
#         (system, apps and session work there; desktop and taskbar need Cinnamon running).
#         Not run from a terminal, it asks nothing and installs the apps ticked by default
#         in apps.sh that are not installed yet.
#  Safe to run again: nothing gets added twice.
# ==========================================================================================
set -uo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
FILES=$HERE/files
# All questions are asked in the terminal, so this also works from a text console
# (Ctrl+Alt+F3) when the desktop is broken. --text is still accepted from older versions.
[[ ${1:-} == --text ]] && shift
MODE=${1:-all}
SESSION=""        # x11 or wayland; asked for when empty
APPS_GIVEN=()     # apps named on the command line: bash setup.sh apps vlc spotify
case $MODE in
  session) SESSION=${2:-} ;;
  apps)    APPS_GIVEN=("${@:2}") ;;
esac

# Same markers as ~/optimize-performance.sh, so both scripts manage the same block.
MARK_BEGIN="# >>> optimize-performance.sh >>>"
MARK_END="# <<< optimize-performance.sh <<<"

WARNINGS=()
STEP=0

# Colors like Ubuntu: orange #E95420 and warm gray #AEA79F on black. A text console
# (Ctrl+Alt+F3) has 16 colors: there its orange-brown and light gray are used.
C_O="" C_OB="" C_G="" C_BAR="" C_0=""
if [[ -t 1 && -z ${NO_COLOR:-} && ${TERM:-dumb} != dumb ]]; then
  if [[ ${COLORTERM:-} == *truecolor* || ${COLORTERM:-} == *24bit* ]]; then
    _o='38;2;233;84;32' _g='38;2;174;167;159' _bg='48;2;233;84;32' _b='1;'
  elif [[ $TERM == linux ]]; then
    _o='33' _g='37' _bg='43' _b=''   # bold would turn orange into yellow here
  else
    _o='38;5;202' _g='38;5;248' _bg='48;5;202' _b='1;'
  fi
  C_O=$'\e['"${_o}m"                    # orange
  C_OB=$'\e['"${_b}${_o}m"              # bold orange
  C_G=$'\e['"${_g}m"                    # gray
  C_BAR=$'\e['"${_b}30;${_bg}m"         # black on orange: titles
  C_0=$'\e[0m'
  unset _o _g _bg _b
fi
title() { echo; echo "$C_BAR $* $C_0"; }
ok()   { echo "  ${C_O}OK$C_0    $*"; }
warn() { echo "  ${C_OB}WARN$C_0  $*"; WARNINGS+=("$*"); }
die()  { echo; echo "  ${C_BAR}ERROR$C_0 $*"; exit 1; }
step() { STEP=$((STEP + 1)); title "$STEP. $*"; }

if [[ $EUID -eq 0 ]]; then
  echo "Run this as your normal user, not with sudo (it asks for your password itself)."; exit 1
fi
usage() { sed -n '3,/^# =====/p' "${BASH_SOURCE[0]}" | sed '$d'; exit 1; }
case $MODE in all|system|apps|desktop|taskbar|session) ;; *) usage ;; esac
case $SESSION in ''|x11|wayland) ;; *) usage ;; esac
. /etc/os-release
[[ ${ID:-} == fedora ]] || die "This script is made for Fedora (this is: ${PRETTY_NAME:-unknown})."
[[ -f $HERE/apps.sh ]] || die "apps.sh is missing: keep it next to setup.sh."
. "$HERE/apps.sh"

HAVE_NVIDIA=false
lspci -nn 2>/dev/null | grep -qE '\[030[02]\]: NVIDIA' && HAVE_NVIDIA=true
IN_CINNAMON=false
[[ ${XDG_CURRENT_DESKTOP:-} == *Cinnamon* && -n ${DISPLAY:-}${WAYLAND_DISPLAY:-} ]] && IN_CINNAMON=true
ON_WAYLAND=false
[[ ${XDG_SESSION_TYPE:-} == wayland ]] && ON_WAYLAND=true
KERNEL_PKG=kernel-cachyos
KERNEL_LABEL="CachyOS standard"
GITHUB_LOGIN=false   # set by the Git app: sign in to GitHub at the end of the run
CHOSEN_APPS=()       # the app IDs to install (picked in choose_apps)

SUDO_STARTED=false
need_sudo() {
  $SUDO_STARTED && return
  if ! sudo -n true 2>/dev/null; then
    sudo -v || die "your password is needed for this part."
  fi
  ( while kill -0 $$ 2>/dev/null; do sudo -n true 2>/dev/null; sleep 50; done ) &>/dev/null &
  SUDO_STARTED=true
}

ensure_rpmfusion() {
  local fv; fv=$(rpm -E %fedora)
  if ! rpm -q rpmfusion-free-release rpmfusion-nonfree-release &>/dev/null; then
    sudo dnf -y install \
      "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-$fv.noarch.rpm" \
      "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-$fv.noarch.rpm" \
      || die "could not add RPM Fusion"
  fi
}

# Versions like 7.3.5-2.cachyos1.fc45.x86_64 of every installed Fedora / CachyOS kernel
installed_kernels() {
  rpm -qa --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' kernel-core kernel-cachyos-core kernel-cachyos-lts-core kernel-cachyos-rt-core
}
newest_kernel() {
  rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' "$1-core" 2>/dev/null | grep -E '^[0-9]' | sort -V | tail -1
}
choose_kernel() {
  local answer
  [[ -t 0 ]] || return 0
  title "Which kernel should boot by default?"
  cat <<'MENU'
  1  Fedora stock       Fedora's standard kernel for everyday use and compatibility.
  2  CachyOS standard   BORE scheduler tuned for responsive desktops and gaming.
  3  CachyOS LTS        Long-term support with BORE and fewer major version changes.
  4  CachyOS RT-BORE    Real-time preemption for low-latency audio and timing-sensitive work.
                         Check driver compatibility, especially with NVIDIA.

  Fedora stays available in the boot menu with any CachyOS choice.
MENU
  while true; do
    read -rp "  Kernel [2] (q to cancel): " answer || cancelled
    case ${answer:-2} in
      1) KERNEL_PKG=kernel; KERNEL_LABEL="Fedora stock" ;;
      2) KERNEL_PKG=kernel-cachyos; KERNEL_LABEL="CachyOS standard" ;;
      3) KERNEL_PKG=kernel-cachyos-lts; KERNEL_LABEL="CachyOS LTS" ;;
      4) KERNEL_PKG=kernel-cachyos-rt; KERNEL_LABEL="CachyOS RT-BORE" ;;
      q|Q) cancelled ;;
      *) echo "  Enter 1, 2, 3 or 4."; continue ;;
    esac
    return 0
  done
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

# NVIDIA's CUDA toolkit (nvcc, cuBLAS, ...). NVIDIA is often months late with a repository
# for a new Fedora, so this uses the newest one, up to this Fedora's version, that has the
# toolkit (and moves to a newer one once it does). The driver stays RPM Fusion's: NVIDIA's
# own driver packages in that repository are excluded, so they can never replace it.
CUDA_REPOS=https://developer.download.nvidia.com/compute/cuda/repos
CUDA_EXCLUDE='nvidia-driver*,kmod-nvidia*,nvidia-kmod*,dkms-nvidia*,nvidia-settings*,nvidia-modprobe*,nvidia-persistenced*,nvidia-xconfig*,nvidia-libXNVCtrl*,libnvidia*,nvidia-driver-assistant*'
cuda_setup() {
  local fv v repo="" have id
  fv=$(rpm -E %fedora)
  for ((v = fv; v >= fv - 3; v--)); do
    if curl -fsSL --max-time 30 "$CUDA_REPOS/fedora$v/x86_64/" 2>/dev/null | grep -q 'cuda-toolkit-[0-9]'; then
      repo=fedora$v; break
    fi
  done
  have=$(ls /etc/yum.repos.d/cuda-fedora*.repo 2>/dev/null | head -1)
  if [[ -n $repo && $have != "/etc/yum.repos.d/cuda-$repo.repo" ]]; then
    sudo rm -f /etc/yum.repos.d/cuda-fedora*.repo
    sudo dnf config-manager addrepo --from-repofile="$CUDA_REPOS/$repo/x86_64/cuda-$repo.repo" &>/dev/null \
      || { warn "could not add NVIDIA's CUDA repository: CUDA toolkit skipped"; return; }
    have=/etc/yum.repos.d/cuda-$repo.repo
  fi
  if [[ ! -f $have ]]; then
    warn "NVIDIA has no CUDA toolkit for Fedora $((fv - 3))-$fv (or no internet): CUDA toolkit skipped"; return
  fi
  local used=${have##*/cuda-}; used=${used%.repo}
  [[ $used == "fedora$fv" ]] || ok "NVIDIA has none for Fedora $fv yet: using its $used repository"
  id=$(sed -n 's/^\[\(.*\)\]$/\1/p' "$have" | head -1)
  sudo dnf config-manager setopt "$id.excludepkgs=$CUDA_EXCLUDE" &>/dev/null \
    || { warn "could not keep NVIDIA's driver packages out: CUDA toolkit skipped"; return; }
  if ! sudo dnf -y install cuda-toolkit gcc-c++; then
    warn "the CUDA toolkit failed to install"; return
  fi
  # nvcc and the other CUDA programs live in /usr/local/cuda/bin: put that on everyone's PATH
  sudo tee /etc/profile.d/cuda.sh >/dev/null <<'EOF'
# Managed by pc-setup/setup.sh: the CUDA toolkit's programs (nvcc, ...)
if [ -d /usr/local/cuda/bin ]; then
  case ":$PATH:" in *:/usr/local/cuda/bin:*) ;; *) PATH=/usr/local/cuda/bin:$PATH ;; esac
fi
EOF
  if [[ -x /usr/local/cuda/bin/nvcc ]]; then
    ok "CUDA toolkit $(/usr/local/cuda/bin/nvcc --version | sed -n 's/.*release \([0-9.]*\).*/\1/p') (nvcc is on the PATH after the next login)"
  else
    warn "CUDA toolkit installed, but /usr/local/cuda/bin/nvcc is missing"
  fi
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
  local level=x86-64-v3 previous
  [[ $KERNEL_PKG == kernel-cachyos-lts ]] && level=x86-64-v2
  if [[ $KERNEL_PKG != kernel ]] && ! /lib64/ld-linux-x86-64.so.2 --help 2>/dev/null | grep -q "$level (supported"; then
    die "$KERNEL_LABEL requires $level. Run setup again and choose Fedora stock."
  fi
  previous=$(sudo grubby --default-kernel)
  [[ -f $previous ]] || die "Could not identify the previous boot kernel."

  step "Update Fedora (can take a while)"
  sudo dnf -y upgrade --refresh || die "the update failed. Check the internet connection and run this again."
  ok "up to date"

  step "Software sources"
  ensure_rpmfusion
  ok "RPM Fusion (free + nonfree)"
  if [[ $KERNEL_PKG != kernel ]]; then
    dnf copr --help &>/dev/null || sudo dnf -y install dnf5-plugins &>/dev/null
    if sudo dnf -y copr enable bieszczaders/kernel-cachyos &>/dev/null; then
      ok "COPR bieszczaders/kernel-cachyos"
    else
      die "Could not enable the CachyOS kernel COPR."
    fi
  fi

  step "Tools this setup uses"
  local tools=(rpmfusion-free-appstream-data rpmfusion-nonfree-appstream-data flatpak
               tuned tuned-ppd mint-y-theme mint-y-icons python3-gobject python3-cairo librsvg2 libXfixes
               libnotify wl-clipboard)
  sudo dnf -y install --skip-unavailable "${tools[@]}" &>/dev/null || warn "some tools failed to install"
  ok "${tools[*]}"

  if $HAVE_NVIDIA; then
    step "NVIDIA driver (RPM Fusion)"
    sudo dnf -y install akmod-nvidia xorg-x11-drv-nvidia-cuda xorg-x11-drv-nvidia-libs.i686 \
      || die "the NVIDIA driver failed to install"
    ok "akmod-nvidia, CUDA, 32-bit libraries"

    step "CUDA toolkit from NVIDIA (nvcc, libraries; several GB)"
    cuda_setup
  fi

  step "Install $KERNEL_LABEL"
  if ! sudo dnf -y install "$KERNEL_PKG" "$KERNEL_PKG-devel-matched"; then
    sudo grubby --set-default "$previous" || warn "Check the boot default before restarting"
    die "Could not install $KERNEL_LABEL and its matching development files."
  fi
  if [[ $KERNEL_PKG != kernel ]]; then
    sudo setsebool -P domain_kernel_load_modules on && ok "SELinux: domain_kernel_load_modules on"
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

  step "Boot $KERNEL_LABEL by default"
  local selected preference=/etc/kernel/install.d/99-prefer-cachyos.install
  selected=$(newest_kernel "$KERNEL_PKG")
  if [[ -z $selected || ! -f /boot/vmlinuz-$selected ]] ||
     { $HAVE_NVIDIA && ! modinfo -k "$selected" nvidia &>/dev/null; }; then
    sudo grubby --set-default "$previous" || warn "Check the boot default before restarting"
    die "Missing boot image or NVIDIA driver for $KERNEL_LABEL ($selected). Check the build log."
  fi
  sudo grubby --set-default "/boot/vmlinuz-$selected" || die "Could not select $selected"
  ok "default: $selected"
  # Replace the previous standard-only hook, including when switching back to Fedora.
  if ! sed "s/@PACKAGE@/$KERNEL_PKG/" "$FILES/99-prefer-cachyos.install" |
       sudo install -Dm755 /dev/stdin "$preference"; then
    warn "Could not save your kernel preference for future updates"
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

  local hook=/etc/kernel/install.d/99-full-preempt.install version
  if sudo install -Dm755 "$FILES/99-full-preempt.install" "$hook"; then
    # Include the running kernel even if this setup just upgraded Fedora.
    while read -r version; do
      [[ -n $version ]] || continue
      if grep -qx CONFIG_PREEMPT_RT=y "/boot/config-$version"; then
        ok "$version already uses real-time preemption"
      elif ! grep -qx CONFIG_PREEMPT_DYNAMIC=y "/boot/config-$version"; then
        warn "Skipping full preemption for $version (dynamic preemption unavailable)"
      elif sudo "$hook" add "$version"; then
        ok "$version preempt=full"
      else
        warn "Could not verify full preemption for $version"
      fi
    done < <({ uname -r; newest_kernel "$KERNEL_PKG"; newest_kernel kernel; } | sort -u)
  else
    warn "Could not install the full preemption hook"
  fi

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

  step "Power profile: latency-performance"
  sudo systemctl enable --now tuned.service tuned-ppd.service &>/dev/null
  gdbus call --system --dest net.hadess.PowerProfiles --object-path /net/hadess/PowerProfiles \
    --method org.freedesktop.DBus.Properties.Set net.hadess.PowerProfiles ActiveProfile "<'performance'>" &>/dev/null
  sleep 2
  tuned-adm active 2>/dev/null | grep -q latency-performance || sudo tuned-adm profile latency-performance
  if tuned-adm active 2>/dev/null | grep -q latency-performance; then ok "latency-performance"; else warn "could not set latency-performance"; fi
}

# ==========================================================================================
desktop_setup() {
  step "Desktop: theme, icons, sounds"
  local deps=(mint-y-theme mint-y-icons python3-gobject python3-cairo librsvg2 libXfixes libnotify wl-clipboard)
  if ! rpm -q "${deps[@]}" &>/dev/null; then
    need_sudo
    sudo dnf -y install "${deps[@]}" &>/dev/null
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
  # Alt+click goes to the app instead of dragging the window (apps that need Alt+click)
  gset org.cinnamon.desktop.wm.preferences mouse-button-modifier ''
  # Fullscreen games skip the compositor: less input lag, more FPS
  gset org.cinnamon.muffin unredirect-fullscreen-windows true
  ok "Mint-Y-Dark-Orange, Mint-Y-Yaru icons, dark apps, Num Lock on, no event sounds, no Alt+drag"

  step "Wallpaper: the moon over the horizon"
  # Two versions: a very wide one for ultrawide monitors (21:9 and wider) and a 16:9 one.
  # With an ultrawide monitor anywhere, the wide one is used (the other monitors show its middle).
  # Copied out of this folder, so the wallpaper stays even if the folder is deleted.
  # "zoom" fills every monitor without stretching; the moon stays centered.
  local sizes s ultrawide=false name=over-the-horizon.png
  sizes=$(gdbus call --session --dest org.Cinnamon --object-path /org/Cinnamon --method org.Cinnamon.Eval \
          'Main.layoutManager.monitors.map(m => m.width + "x" + m.height).join(" ")' 2>/dev/null \
          | grep -oE '[0-9]+x[0-9]+')
  [[ -n $sizes ]] || sizes=$(xrandr --listmonitors 2>/dev/null | sed -nE 's#.* ([0-9]+)/[0-9]+x([0-9]+)/.*#\1x\2#p')
  for s in $sizes; do
    (( ${s%x*} * 100 / ${s#*x} >= 200 )) && ultrawide=true
  done
  $ultrawide && name=over-the-horizonWide.png
  local wp=~/.local/share/backgrounds/$name
  if install -Dm644 "$FILES/$name" "$wp"; then
    gset org.cinnamon.desktop.background picture-uri "file://$wp"
    gset org.cinnamon.desktop.background picture-options 'zoom'
    gset org.cinnamon.desktop.background primary-color '#000000'
    # Newer Cinnamon keeps a wallpaper per monitor in this list (one entry = same on all monitors)
    if gsettings writable org.cinnamon.desktop.background picture-uri-list &>/dev/null; then
      gsettings set org.cinnamon.desktop.background background-mode 'mirror'
      gsettings set org.cinnamon.desktop.background picture-uri-list "[{'picture-uri': <'file://$wp'>,
        'picture-options': <'zoom'>, 'color-shading-type': <'solid'>, 'primary-color': <'#000000'>,
        'secondary-color': <'#000000'>}]"
    fi
    ok "wallpaper set: $($ultrawide && echo 'wide version (ultrawide monitor found)' || echo '16:9 version') ($wp)"
  else
    warn "files/$name is missing: wallpaper left as it was"
  fi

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

  # Wayland: only Cinnamon itself can see and hide the pointer there, so the same feature is a
  # Cinnamon extension. It reads the same settings file, and stays idle in X11 sessions, where
  # the program above does the job.
  local ext=cursor-shake@pc-setup exts
  if [[ -f $FILES/$ext/extension.js ]]; then
    install -Dm644 -t ~/.local/share/cinnamon/extensions/$ext "$FILES/$ext/extension.js" "$FILES/$ext/metadata.json"
    [[ -f ~/.config/cursor-shake.conf ]] || cp "$FILES/cursor-shake.conf" ~/.config/cursor-shake.conf
    exts=$(gsettings get org.cinnamon enabled-extensions)
    if ! grep -q "'$ext'" <<< "$exts"; then
      if [[ $exts == *"[]"* ]]; then exts="['$ext']"; else exts="${exts%]}, '$ext']"; fi
      gsettings set org.cinnamon enabled-extensions "$exts"   # Cinnamon loads it right away
    elif $IN_CINNAMON; then  # already on: load the new version now
      dbus-send --session --print-reply --dest=org.Cinnamon /org/Cinnamon org.Cinnamon.ReloadXlet \
        string:"$ext" string:'EXTENSION' &>/dev/null
    fi
    ok "Wayland shake-cursor installed ($ext, 8 ms idle sampling, full-rate enlarged tracking)"
  else
    warn "files/$ext is missing: no shake-cursor on Wayland"
  fi

  step "Screenshots: Print = select any area -> copied AND saved (like Windows 11)"
  if [[ -f $FILES/screen-snip ]]; then
    install -Dm755 "$FILES/screen-snip" ~/.local/bin/screen-snip
    # Print: the screen freezes and darkens on every monitor, drag anywhere, let go.
    # Cinnamon's own full-screen shortcut on Print steps aside; Shift+Print stays Cinnamon's
    # "save an area". Reuses the same shortcut slot when run again.
    local kb=org.cinnamon.desktop.keybindings list slot="" c i=0
    list=$(gsettings get $kb custom-list)
    for c in $(grep -o 'custom[0-9]*' <<< "$list"); do
      gsettings get "$kb.custom-keybinding:/org/cinnamon/desktop/keybindings/custom-keybindings/$c/" command \
        | grep -qE 'screen-snip|flameshot gui' && slot=$c
    done
    if [[ -z $slot ]]; then
      while grep -q "'custom$i'" <<< "$list"; do i=$((i + 1)); done
      slot=custom$i
    fi
    local path="$kb.custom-keybinding:/org/cinnamon/desktop/keybindings/custom-keybindings/$slot/"
    gsettings set $kb.media-keys screenshot "[]"
    [[ $(gsettings get $kb.media-keys area-screenshot) == "@as []" ]] && gsettings reset $kb.media-keys area-screenshot
    gsettings set "$path" name 'Screenshot: select an area (copy + save)'
    gsettings set "$path" command "$HOME/.local/bin/screen-snip"   # works on X11 and Wayland
    gsettings set "$path" binding "['Print']"
    if ! grep -q "'$slot'" <<< "$list"; then
      if [[ $list == *"[]"* ]]; then list="['$slot']"; else list="${list%]}, '$slot']"; fi
    fi
    # Cinnamon only re-reads custom shortcuts when this list changes: clear it, then set it,
    # so the new key works right away.
    gsettings set $kb custom-list "[]"
    gsettings set $kb custom-list "$list"
    ok "Print: select an area -> copied to the clipboard and saved in ~/Pictures/Screenshots"
  else
    warn "files/screen-snip is missing: screenshot shortcut skipped"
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
    # nvidia-settings needs an X11 session; on Wayland this autostart does nothing (the
    # GPU minimum clock service still keeps the clocks up there).
    if $ON_WAYLAND; then
      ok "NVIDIA PowerMizer: applies at every X11 login (not available on Wayland)"
    elif nvidia-settings -a '[gpu:0]/GPUPowerMizerMode=1' &>/dev/null; then
      ok "NVIDIA PowerMizer: Prefer Maximum Performance"
    else
      warn "could not set NVIDIA PowerMizer (it is tried again at every login)"
    fi
  fi
  if [[ -f /usr/share/applications/steam.desktop ]]; then
    [[ -f ~/.config/autostart/steam.desktop ]] || cp /usr/share/applications/steam.desktop ~/.config/autostart/
    ok "Steam"
  fi
}

# ==========================================================================================
# Login session: X11 (everything here works) or Wayland (newer; a few extras are X11-only).
# The choice is stored in your account (AccountsService), which LightDM reads at login.
ACCOUNT=/org/freedesktop/Accounts/User$(id -u)
session_name() { [[ $1 == wayland ]] && echo cinnamon-wayland || echo cinnamon; }
session_file() {
  [[ $1 == wayland ]] && echo /usr/share/wayland-sessions/cinnamon-wayland.desktop \
                      || echo /usr/share/xsessions/cinnamon.desktop
}
current_session() {  # x11 or wayland: what starts at the next login
  local s
  s=$(busctl get-property org.freedesktop.Accounts "$ACCOUNT" org.freedesktop.Accounts.User XSession 2>/dev/null)
  [[ $s == 's "cinnamon-wayland"' ]] && echo wayland || echo x11
}

# Asks once, at the start, so a long run is never stuck waiting for an answer halfway.
choose_session() {
  [[ -n $SESSION ]] && return
  local def ans; def=$(current_session)
  if [[ ! -t 0 ]]; then SESSION=$def; return; fi   # not run from a terminal: keep what is set
  title "Which desktop should start when you log in?"
  echo "  ${C_OB} 1)$C_0 X11      ${C_G}everything this script sets up works (recommended)$C_0"
  echo "  ${C_OB} 2)$C_0 Wayland  ${C_G}newer. Not working there yet: NVIDIA PowerMizer (the GPU minimum clock still works)$C_0"
  echo "  ${C_G}You can switch later on the login screen, or with: bash $0 session$C_0"
  while :; do
    read -rp "  Choose 1 or 2 [$([[ $def == wayland ]] && echo 2 || echo 1)]: " ans || cancelled
    case ${ans,,} in
      '')        SESSION=$def; break ;;
      1|x11)     SESSION=x11; break ;;
      2|wayland) SESSION=wayland; break ;;
    esac
  done
}

# NVIDIA bug 7126445: simultaneous flips can stall multiple displays at login.
# https://github.com/NVIDIA/open-gpu-kernel-modules/issues/1553
FLIP_SYNC_REBOOT=false
configure_nvidia_flip_sync() {
  $HAVE_NVIDIA || return 0
  local k output count=0 arg=nvidia_modeset.opportunistic_flip_sync=0
  for output in /sys/class/drm/card*-*/status; do
    [[ -r $output ]] && grep -qx connected "$output" && (( ++count ))
  done
  (( count >= 2 )) || return 0

  # Check the modules on disk so this also works before the first reboot.
  for k in $(installed_kernels); do
    [[ $(modinfo -k "$k" -F version nvidia_modeset 2>/dev/null) == 620.* ]] || continue
    modinfo -k "$k" -F parm nvidia_modeset 2>/dev/null | grep -q '^opportunistic_flip_sync:' || continue
    step "NVIDIA 620 multi-monitor workaround"
    need_sudo
    if ! sudo grubby --update-kernel=ALL --args="$arg"; then
      warn "could not set $arg. Check the boot entries before trying Wayland."
      return 1
    fi
    ok "set $arg for all boot entries"
    if [[ $(cat /sys/module/nvidia_modeset/parameters/opportunistic_flip_sync 2>/dev/null) != N ]]; then
      FLIP_SYNC_REBOOT=true
      ok "reboot before starting Wayland to apply the NVIDIA workaround"
    fi
    return 0
  done
  return 0
}

session_setup() {
  if [[ $SESSION == wayland ]]; then step "Login session: Wayland"; else step "Login session: X11"; fi
  if [[ ! -f $(session_file "$SESSION") ]]; then
    warn "$(session_file "$SESSION") is missing: login session left as $(current_session)"; return
  fi
  if [[ $SESSION == wayland && $(cat /sys/module/nvidia_drm/parameters/modeset 2>/dev/null) == N ]]; then
    warn "NVIDIA kernel modesetting is off; Wayland needs it (add nvidia-drm.modeset=1 to the kernel options)"
  fi
  local name; name=$(session_name "$SESSION")
  # LightDM reads XSession; Session is the newer name for the same thing (GDM, other tools)
  if busctl call org.freedesktop.Accounts "$ACCOUNT" org.freedesktop.Accounts.User SetXSession s "$name" &>/dev/null; then
    busctl call org.freedesktop.Accounts "$ACCOUNT" org.freedesktop.Accounts.User SetSession s "$name" &>/dev/null
  else
    printf '[Desktop]\nSession=%s\n' "$name" > ~/.dmrc   # no AccountsService: LightDM falls back to this
  fi
  ok "next login starts: $([[ $SESSION == wayland ]] && echo 'Cinnamon (Wayland)' || echo 'Cinnamon (X11)')"
  local now=x11; $ON_WAYLAND && now=wayland
  if $IN_CINNAMON && ! $FLIP_SYNC_REBOOT && [[ $now != "$SESSION" ]]; then
    ok "this desktop is still $now: log out and back in to switch"
  fi
  if [[ $SESSION == wayland ]]; then
    ok "on Wayland: Print screenshot and shake-to-grow cursor work; NVIDIA PowerMizer does not"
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
# The questions, all asked at the start so a long run never waits for an answer halfway.
# They are plain terminal menus, so they also work from a text console (Ctrl+Alt+F3).
cancelled() { echo "Cancelled: nothing was changed."; exit 0; }
PARTS=""                      # the parts that run, e.g. " system apps desktop taskbar session "
has() { [[ $PARTS == *" $1 "* ]]; }
# A number from a menu answer: 1 .. MAX, or empty when it is not one ("08" is 8, not octal)
menu_number() {  # ANSWER MAX
  [[ $1 =~ ^[0-9]+$ ]] && (( 10#$1 >= 1 && 10#$1 <= $2 )) && echo $((10#$1))
}

# A list where you tick and untick by number. Type several at once (1 3 5), a = all,
# n = none, Enter = done. q returns 1 (cancel, or back in the app categories).
# checklist QWORD ON NAME DESC NOTE ID...   (ON NAME DESC NOTE: names of associative arrays)
checklist() {
  local qword=$1; local -n _on=$2 _name=$3 _desc=$4 _note=$5; shift 5
  local _ids=("$@") _id _i _n _w=4 _ans _box
  for _id in "${_ids[@]}"; do (( ${#_name[$_id]} > _w )) && _w=${#_name[$_id]}; done
  while :; do
    for _i in "${!_ids[@]}"; do
      _id=${_ids[_i]}
      if [[ ${_on[$_id]} == TRUE ]]; then _box="$C_O[x]$C_0"; else _box="$C_G[ ]$C_0"; fi
      printf "  $C_OB%2d)$C_0 %s %-${_w}s  $C_G%s$C_0%s\n" $((_i + 1)) "$_box" "${_name[$_id]}" \
        "${_desc[$_id]}" "${_note[$_id]:+  $C_O(${_note[$_id]})$C_0}"
    done
    printf "  ${C_G}Numbers to tick/untick (like: 1 3), a = all, n = none, Enter = done, q = %s$C_0\n" "$qword"
    read -rp "  > " _ans || return 1
    case ${_ans,,} in
      '') return 0 ;;
      q)  return 1 ;;
      a)  for _id in "${_ids[@]}"; do _on[$_id]=TRUE; done; continue ;;
      n)  for _id in "${_ids[@]}"; do _on[$_id]=FALSE; done; continue ;;
    esac
    for _n in ${_ans//,/ }; do
      if _i=$(menu_number "$_n" ${#_ids[@]}); then
        _id=${_ids[_i - 1]}
        if [[ ${_on[$_id]} == TRUE ]]; then _on[$_id]=FALSE; else _on[$_id]=TRUE; fi
      else
        echo "  $C_O'$_n' is not on the list$C_0"
      fi
    done
  done
}

choose_parts() {
  case $MODE in
    all)     ;;
    desktop) PARTS=" desktop taskbar session "; return ;;
    *)       PARTS=" $MODE "; return ;;
  esac
  local ids=(system apps) id
  $IN_CINNAMON && ids+=(desktop taskbar)
  ids+=(session)
  declare -A on=() none=() \
    name=([system]="System" [apps]="Apps" [desktop]="Desktop" [taskbar]="Taskbars" [session]="Login session") \
    desc=([system]="Fedora updates, NVIDIA driver, kernel choice, speed tuning"
          [apps]="you pick them next"
          [desktop]="theme, icons, cursor, wallpaper, Print key screenshots"
          [taskbar]="a taskbar on every monitor"
          [session]="X11 or Wayland (you choose next)")
  for id in "${ids[@]}"; do on[$id]=TRUE; done
  if [[ -t 0 ]]; then
    title "What should be set up?"
    echo "  ${C_G}Everything is safe to run again: nothing gets added twice.$C_0"
    $IN_CINNAMON || echo "  ${C_G}Desktop and Taskbars are not listed: they need the Cinnamon desktop to be running.$C_0"
    checklist cancel on name desc none "${ids[@]}" || cancelled
  fi
  PARTS=" "
  for id in "${ids[@]}"; do [[ ${on[$id]} == TRUE ]] && PARTS+="$id "; done
  [[ $PARTS == " " ]] && cancelled
  return 0
}

choose_apps() {
  CHOSEN_APPS=()
  catalog
  local id
  if (( ${#APPS_GIVEN[@]} )); then
    for id in "${APPS_GIVEN[@]}"; do
      [[ -v APP_NAME[$id] ]] || die "unknown app '$id'. The apps are: ${APP_IDS[*]}"
    done
    CHOSEN_APPS=("${APPS_GIVEN[@]}"); return
  fi
  # Ticked to start with: the apps that are "on" in apps.sh and not installed yet
  declare -gA TICK=() INSTALLED=()
  local groups=() g
  for id in "${APP_IDS[@]}"; do
    INSTALLED[$id]=""; app_installed "$id" && INSTALLED[$id]=installed
    TICK[$id]=FALSE; [[ ${APP_DEFAULT[$id]} == on && -z ${INSTALLED[$id]} ]] && TICK[$id]=TRUE
    [[ " ${groups[*]} " == *" ${APP_GROUP[$id]} "* ]] || groups+=("${APP_GROUP[$id]}")
  done
  if [[ -t 0 ]]; then
    # The categories first; open one to tick its apps; Enter when done
    local names n t i ans w=4
    for g in "${groups[@]}"; do (( ${#g} > w )) && w=${#g}; done
    while :; do
      title "Which apps should be installed?"
      echo "  ${C_G}Open a category to tick its apps. Installed apps start unticked: tick one to update it.$C_0"
      echo "  ${C_G}Unticking never removes anything.$C_0"
      for i in "${!groups[@]}"; do
        g=${groups[i]}; names=""; n=0; t=0
        for id in "${APP_IDS[@]}"; do
          [[ ${APP_GROUP[$id]} == "$g" ]] || continue
          n=$((n + 1))
          [[ ${TICK[$id]} == TRUE ]] && { t=$((t + 1)); names+="${names:+, }${APP_NAME[$id]}"; }
        done
        printf "  $C_OB%2d)$C_0 %-${w}s  $C_O%2d$C_0 of %-2d ticked\n" $((i + 1)) "$g" "$t" "$n"
        [[ -n $names ]] && fold -s -w 70 <<<"$names" | sed "s/^/        $C_G/; s/\$/$C_0/"
      done
      echo "  ${C_G}Category number, Enter = continue, q = cancel$C_0"
      read -rp "  > " ans || cancelled
      case ${ans,,} in
        '') break ;;
        q)  cancelled ;;
      esac
      if i=$(menu_number "$ans" ${#groups[@]}); then choose_in_group "${groups[i - 1]}"
      else echo "  $C_O'$ans' is not on the list$C_0"; fi
    done
  fi
  for id in "${APP_IDS[@]}"; do [[ ${TICK[$id]} == TRUE ]] && CHOSEN_APPS+=("$id"); done
  return 0
}

choose_in_group() {  # GROUP: tick its apps (q = back, keeps the ticks as they were)
  local g=$1 id ids=()
  declare -A before=()
  for id in "${APP_IDS[@]}"; do
    [[ ${APP_GROUP[$id]} == "$g" ]] || continue
    ids+=("$id"); before[$id]=${TICK[$id]}
  done
  title "$g: tick the apps to install"
  checklist back TICK APP_NAME APP_DESC INSTALLED "${ids[@]}" && return 0
  for id in "${ids[@]}"; do TICK[$id]=${before[$id]}; done
}

# Name and email for git commits, when Git is chosen and git does not know them yet
ask_git_identity() {
  [[ " ${CHOSEN_APPS[*]} " == *" git "* ]] || return 0
  GIT_NAME=$(git config --global user.name 2>/dev/null); GIT_EMAIL=$(git config --global user.email 2>/dev/null)
  [[ -n $GIT_NAME && -n $GIT_EMAIL ]] && return 0
  [[ -t 0 ]] || return 0
  title "Git: your name and email for commits (GitHub shows them on your commits)"
  read -rp "  Name:  " GIT_NAME
  read -rp "  Email: " GIT_EMAIL
}

confirm_start() {
  [[ -t 0 ]] || return 0
  local id ans
  title "Ready to set up"
  has system && echo "  ${C_O}•$C_0 System: updates, drivers, $KERNEL_LABEL, tuning"
  if has apps; then
    echo "  ${C_O}•$C_0 ${#CHOSEN_APPS[@]} app(s)"
    for id in "${CHOSEN_APPS[@]}"; do echo "      $C_G${APP_NAME[$id]}$C_0"; done
  fi
  has desktop && echo "  ${C_O}•$C_0 Desktop look"
  has taskbar && echo "  ${C_O}•$C_0 Taskbars"
  has session && echo "  ${C_O}•$C_0 Login session: $([[ $SESSION == wayland ]] && echo Wayland || echo X11)"
  if has system || has apps; then echo "  ${C_G}This can take a while (15-30 min for everything).$C_0"; fi
  read -rp "  Start? [Y/n] " ans || cancelled
  [[ -z $ans || ${ans,,} == y* ]] || cancelled
}

# ==========================================================================================
finish() {
  local msg
  if (( ${#WARNINGS[@]} )); then
    msg="$C_BAR Finished with ${#WARNINGS[@]} warning(s): $C_0"$'\n'"$(printf "  $C_OB-$C_0 %s\n" "${WARNINGS[@]}")"
  else
    msg="$C_BAR Finished without problems $C_0"
  fi
  if has system; then
    msg+=$'\n'$(cat <<'EOF'

Reboot to start the selected kernel and load updated drivers.

IN THE BIOS (Linux cannot change these; the biggest gains on a Ryzen). Names differ per brand:
  - RAM speed: turn on the memory profile: XMP / EXPO / DOCP / A-XMP -> Profile 1.
    (Without it RAM often runs at 2133 MT/s.) If the PC gets unstable, set 3200 by hand.
  - CPU clock control: "AMD Cool'n'Quiet" = Enabled, and under AMD CBS > NBIO Common Options >
    SMU Common Options: CPPC = Enabled, CPPC Preferred Cores = Enabled (lets Linux use amd-pstate).
  - Resizable BAR: "Above 4G Decoding" = Enabled and "Re-Size BAR Support" = Enabled/Auto.
  - Secure Boot: Disabled.

CHECK AFTER THE REBOOT:
  uname -r                                                   -> shows the running kernel version
  nvidia-smi                                                 -> shows your GPU
  cat /sys/devices/system/cpu/cpufreq/policy0/scaling_driver -> amd-pstate-epp is best
  udevadm info -e | grep CONFIGURED_SPEED                    -> your RAM's rated speed

New monitor later? In this folder run:  bash setup.sh taskbar
More apps later? In this folder run:    bash setup.sh apps
In Steam, per game:  Properties > Launch Options:  gamemoderun %command%
EOF
)
  fi
  echo; echo "$msg"
  if has system && [[ -t 0 ]]; then
    local ans
    read -rp "  Reboot now to start the new kernel and driver? [y/N] " ans && [[ ${ans,,} == y* ]] && systemctl reboot
  fi
  return 0
}

if [[ $MODE == desktop || $MODE == taskbar ]] && ! $IN_CINNAMON; then
  die "run this from a terminal inside the Cinnamon desktop."
fi
choose_parts
has system  && choose_kernel
has apps    && choose_apps
ask_git_identity
has session && choose_session
confirm_start
if has system || has apps || has desktop; then need_sudo; fi

if [[ $MODE == all ]] && ! $IN_CINNAMON; then
  warn "not inside a Cinnamon desktop: desktop and taskbars skipped (log in to Cinnamon, then: bash $0 desktop)"
fi
has system  && system_setup
has apps    && apps_setup
has desktop && desktop_setup
has taskbar && taskbar_setup
if has system || { has session && [[ $SESSION == wayland ]]; }; then
  if ! configure_nvidia_flip_sync && has session && [[ $SESSION == wayland ]]; then
    die "Wayland login left unchanged because the NVIDIA workaround failed."
  fi
fi
has session && session_setup
$GITHUB_LOGIN && github_login
finish
