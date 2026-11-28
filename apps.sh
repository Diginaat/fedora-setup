# shellcheck shell=bash
# ==========================================================================================
#  pc-setup/apps.sh  -  the software you can pick in setup.sh (setup.sh reads this file)
#
#  TO ADD AN APP: add one line to catalog() below. It shows up in the list right away.
#
#    app  ID  GROUP  DEFAULT  "Name"  "What it is"  HOW  WHAT...
#
#    ID       short name, no spaces (also used as: bash setup.sh apps ID ID ...)
#    GROUP    the group it is listed under; it also puts the app in that part of the start menu:
#               Games -> Games          Internet -> Internet        Media -> Multimedia
#               Creative -> Graphics    Development -> Development  Office -> Office
#               Tools -> Accessories    System -> Administration    (other groups, like AI: left as the app says)
#             In the app list, the groups are the categories you open, in the order they first appear here.
#    DEFAULT  on = ticked when the list opens, off = not ticked
#    HOW and WHAT:
#      dnf      PACKAGE...              packages from Fedora or RPM Fusion
#      repo     REPO-FILE-URL PACKAGE...  add that .repo file first, then install the packages
#      flatpak  APP-ID                  from Flathub (the ID is in the address on flathub.org)
#      github   OWNER/REPO PACKAGE      the newest x86_64 .rpm from that GitHub project's releases,
#                                       checked against the SHA-256 GitHub keeps for it;
#                                       PACKAGE is the package name inside the .rpm
#      run      FUNCTION [ARGS]         your own install function (see the examples below);
#                                       if FUNCTION_installed exists, it tells the list whether the
#                                       app is installed already, and FUNCTION_desktop which menu
#                                       entries (.desktop files) it has, so it goes in the right menu
#
#  Ticking an app that is installed already updates it where that makes sense.
#  Unticking an app never removes it.
# ==========================================================================================

catalog() {
  #   ID         GROUP        DEFAULT  "Name"                  "What it is"                                   HOW      WHAT
  app steam      Games        on   "Steam"                     "Game store and launcher"                      dnf      steam
  app lutris     Games        on   "Lutris"                    "Runs games from other stores (Epic, GOG...)"  dnf      lutris
  app gamemode   Games        on   "GameMode + MangoHud"       "Game performance mode and FPS overlay"        dnf      gamemode mangohud
  app brave      Internet     on   "Brave Origin"              "Web browser"                                  repo     https://brave-browser-rpm-release.s3.brave.com/brave-browser.repo brave-origin
  app discord    Internet     on   "Discord"                   "Chat and voice calls"                         dnf      discord
  app vlc        Media        on   "VLC"                       "Plays any video or music file"                dnf      vlc
  app spotify    Media        on   "Spotify"                   "Music streaming"                              flatpak  com.spotify.Client
  app blender    Creative     on   "Blender"                   "3D modelling and animation (newest LTS)"      run      install_blender
  app artcraft   Creative     on   "ArtCraft Launcher"         "Installs, updates and opens the ArtCraft apps" github  storytold/craft-launcher artcraft-launcher
  app sculptforge Creative    on   "SculptForge"               "3D sculpting for VFX, animation and games"    github   islandmed/SculptForge sculptforge
  app krita      Creative     on   "Krita"                     "Digital painting and drawing"                 dnf      krita
  app tahoma2d   Creative     on   "Tahoma2D"                  "2D animation and stop motion (newest)"        run      install_tahoma2d
  app vscode     Development  on   "Visual Studio Code"        "Code editor from Microsoft"                   run      install_vscode
  app git        Development  on   "Git + GitHub sign-in"      "Git, the GitHub CLI, and signing in to GitHub" run     install_git
  app go         Development  on   "Go"                        "The Go programming language (newest)"         run      install_go
  dotnet_apps    # .NET: the newest LTS and the two versions before it, read from Microsoft's list
  app docker     Development  on   "Docker"                    "Runs apps in containers (Docker Engine + Compose)" run  install_docker
  app claude     AI           on   "Claude Code"               "Anthropic's AI coding assistant in the terminal" run    install_claude
  app codex      AI           on   "Codex"                     "OpenAI's AI coding assistant in the terminal" run      install_codex
  app opencode   AI           on   "OpenCode"                  "Open-source AI coding assistant in the terminal" run   install_opencode
  app timeshift  System       on   "Timeshift"                 "System snapshots: undo a bad update"          dnf      timeshift
}

# ==========================================================================================
#  The machinery behind the list. Nothing below needs changing to add an app.
# ==========================================================================================
APP_IDS=()
declare -A APP_GROUP APP_DEFAULT APP_NAME APP_DESC APP_HOW APP_WHAT
app() {
  local id=$1
  APP_IDS+=("$id")
  APP_GROUP[$id]=$2; APP_DEFAULT[$id]=$3; APP_NAME[$id]=$4; APP_DESC[$id]=$5; APP_HOW[$id]=$6
  shift 6; APP_WHAT[$id]="$*"
}

app_installed() {  # ID
  local id=$1 what; read -ra what <<<"${APP_WHAT[$id]}"
  case ${APP_HOW[$id]} in
    dnf)     rpm -q "${what[@]}" &>/dev/null ;;
    repo)    rpm -q "${what[@]:1}" &>/dev/null ;;
    flatpak) flatpak info "${what[0]}" &>/dev/null ;;
    github)  rpm -q "${what[1]}" &>/dev/null ;;
    run)     declare -F "${what[0]}_installed" >/dev/null && "${what[0]}_installed" "${what[@]:1}" ;;
    *)       return 1 ;;
  esac
}

app_install() {  # ID
  local id=$1 what f; read -ra what <<<"${APP_WHAT[$id]}"
  case ${APP_HOW[$id]} in
    dnf)
      sudo dnf -y install "${what[@]}" ;;
    repo)
      f=/etc/yum.repos.d/${what[0]##*/}
      if [[ ! -f $f ]] && ! sudo dnf config-manager addrepo --from-repofile="${what[0]}" &>/dev/null; then
        warn "${APP_NAME[$id]}: could not add its repository"; return 1
      fi
      sudo dnf -y install "${what[@]:1}" ;;
    flatpak)
      ensure_flathub || return 1
      sudo flatpak install -y --noninteractive flathub "${what[0]}" ;;
    github)
      install_github_rpm "${what[@]}" ;;
    run)
      "${what[@]}" ;;
    *)
      warn "${APP_NAME[$id]}: unknown HOW '${APP_HOW[$id]}' in apps.sh"; return 1 ;;
  esac
}

apps_setup() {  # installs CHOSEN_APPS
  local id n=0
  (( ${#CHOSEN_APPS[@]} )) || { step "Apps"; ok "none chosen"; return; }
  need_sudo
  ensure_rpmfusion
  for id in "${CHOSEN_APPS[@]}"; do
    n=$((n + 1))
    step "App $n of ${#CHOSEN_APPS[@]}: ${APP_NAME[$id]}"
    if app_install "$id" && app_installed "$id"; then
      [[ ${APP_HOW[$id]} == run ]] || ok "${APP_NAME[$id]}"
      app_place_in_menu "$id"
    elif [[ ${APP_HOW[$id]} != run ]]; then
      warn "${APP_NAME[$id]} did not install"
    fi
  done
}

# --- Start menu: every app under the menu section of its GROUP, and only there ------------
# Apps pick their own menu categories, and not always well (the ArtCraft Launcher says
# "Utility", so it lands in Accessories; Steam says Internet AND Games). A small file per app in
# ~/.config/menus/pc-setup/ moves its entry without touching the app's own files, so it keeps
# working when the app updates. Your menu (~/.config/menus/cinnamon-applications.menu) reads
# that folder AFTER the normal menu; Cinnamon's own override folder is read before it, too
# early to take an entry out of a section.
declare -A MENU_SECTION=([Games]=Games [Internet]=Internet [Media]=Multimedia [Creative]=Graphics
                         [Development]=Development [Office]=Office [Tools]=Accessories [System]=Administration)
declare -A SECTION_CATEGORY=([Games]=Game [Internet]=Network [Multimedia]=AudioVideo [Graphics]=Graphics
                             [Development]=Development [Office]=Office [Accessories]=Utility [Administration]=System)
MENU_SECTIONS=(Accessories "Universal Access" Development Education Games Graphics Internet Multimedia
               Office Science System Other Preferences Administration)
MAIN_CATEGORIES=(Utility Development Education Game Graphics Network AudioVideo Office Science System Settings)
MENU_DIR=~/.config/menus/pc-setup
USER_MENU=~/.config/menus/cinnamon-applications.menu

ensure_user_menu() {
  if [[ ! -f $USER_MENU ]]; then
    mkdir -p "${USER_MENU%/*}"
    cat >"$USER_MENU" <<'EOF'
<!DOCTYPE Menu PUBLIC "-//freedesktop//DTD Menu 1.0//EN"
 "http://www.freedesktop.org/standards/menu-spec/1.0/menu.dtd">
<!-- The normal Cinnamon menu, then the changes in ~/.config/menus/pc-setup (made by pc-setup/apps.sh) -->
<Menu>
  <Name>Applications</Name>
  <MergeFile type="parent">/etc/xdg/menus/cinnamon-applications.menu</MergeFile>
  <MergeDir>pc-setup</MergeDir>
</Menu>
EOF
  elif ! grep -q '<MergeDir>pc-setup</MergeDir>' "$USER_MENU"; then
    # You edited the menu already (Cinnamon's menu editor): add the folder as the last thing it reads
    local tmp; tmp=$(mktemp)
    tac "$USER_MENU" | awk '!done && /<\/Menu>/ {print; print "  <MergeDir>pc-setup</MergeDir>"; done=1; next} {print}' \
      | tac >"$tmp" && cat "$tmp" >"$USER_MENU"
    rm -f "$tmp"
  fi
  mkdir -p "$MENU_DIR"
}

app_desktop_files() {  # ID -> the app's .desktop files
  local id=$1 what; read -ra what <<<"${APP_WHAT[$id]}"
  case ${APP_HOW[$id]} in
    dnf)     rpm -ql "${what[@]}" ;;
    repo)    rpm -ql "${what[@]:1}" ;;
    github)  rpm -ql "${what[1]}" ;;
    flatpak) ls -d /var/lib/flatpak/exports/share/applications/"${what[0]}"*.desktop ;;
    run)     declare -F "${what[0]}_desktop" >/dev/null && "${what[0]}_desktop" ;;
  esac 2>/dev/null | grep -E '/applications/[^/]+\.desktop$'
}

app_place_in_menu() {  # ID
  local id=$1 section want f name cats c s other out moved=()
  section=${MENU_SECTION[${APP_GROUP[$id]}]:-}
  [[ -n $section ]] || return 0
  want=${SECTION_CATEGORY[$section]}
  ensure_user_menu
  while read -r f; do
    [[ -f $f ]] || continue
    grep -qE '^(NoDisplay|Hidden)=true' "$f" && continue      # not shown in the menu anyway
    name=${f##*/}
    out=$MENU_DIR/${name%.desktop}.menu
    cats=";$(sed -n 's/^Categories=//p' "$f" | head -1);"
    other=false
    for c in "${MAIN_CATEGORIES[@]}"; do [[ $c != "$want" && $cats == *";$c;"* ]] && other=true; done
    if ! $other && [[ $cats == *";$want;"* ]]; then rm -f "$out"; continue; fi   # already right
    {
      echo '<!DOCTYPE Menu PUBLIC "-//freedesktop//DTD Menu 1.0//EN"'
      echo ' "http://www.freedesktop.org/standards/menu-spec/1.0/menu.dtd">'
      echo "<!-- Managed by pc-setup/apps.sh: show $name under $section, and only there -->"
      echo '<Menu>'
      echo '  <Name>Applications</Name>'
      for s in "${MENU_SECTIONS[@]}"; do
        if [[ $s == "$section" ]]; then echo "  <Menu><Name>$s</Name><Include><Filename>$name</Filename></Include></Menu>"
        else echo "  <Menu><Name>$s</Name><Exclude><Filename>$name</Filename></Exclude></Menu>"; fi
      done
      echo '</Menu>'
    } >"$out"
    moved+=("$name")
  done < <(app_desktop_files "$id")
  (( ${#moved[@]} )) && ok "start menu: ${APP_NAME[$id]} moved to $section"
  return 0
}

ensure_flathub() {
  sudo flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo &>/dev/null
  # Fedora may have added Flathub switched off or filtered down to a few apps: turn it fully on
  sudo flatpak remote-modify --enable --no-filter flathub &>/dev/null
  flatpak remotes --system 2>/dev/null | grep -q '^flathub' || { warn "could not add Flathub"; return 1; }
}

# GitHub's API allows 60 calls an hour without signing in; with your GitHub sign-in (gh) 5000
github_api() {  # PATH like repos/OWNER/REPO/releases/latest
  local token auth=(); token=$(gh auth token 2>/dev/null)
  [[ -n $token ]] && auth=(-H "Authorization: Bearer $token")
  curl -fsSL --max-time 30 "${auth[@]}" "https://api.github.com/$1"
}

# The newest release's file NAME of a GitHub project: prints "tag url sha256" (sha256 "-" if none)
github_asset() {  # OWNER/REPO NAME
  github_api "repos/$1/releases/latest" 2>/dev/null | python3 -c '
import json, sys
r = json.load(sys.stdin)
a = next(a for a in r["assets"] if a["name"] == sys.argv[1])
print(r["tag_name"], a["browser_download_url"], (a.get("digest") or "-").removeprefix("sha256:"))
' "$2" 2>/dev/null
}

# The newest x86_64 .rpm of a GitHub project, checked against the SHA-256 GitHub keeps for it
install_github_rpm() {  # OWNER/REPO PACKAGE
  local repo=$1 pkg=$2 info tag file url sum ver have tmp
  info=$(github_api "repos/$repo/releases/latest" 2>/dev/null | python3 -c '
import json, re, sys
r = json.load(sys.stdin)
for a in r.get("assets", []):
    if re.search(r"(x86_64|amd64)\.rpm$", a["name"]):
        print(r["tag_name"], a["name"], a["browser_download_url"], (a.get("digest") or "-").removeprefix("sha256:"))
        break
' 2>/dev/null)
  read -r tag file url sum <<<"$info"
  if [[ -z $file ]]; then warn "$repo: no x86_64 .rpm in its newest GitHub release"; return 1; fi
  ver=${tag#v}
  have=$(rpm -q --qf '%{VERSION}' "$pkg" 2>/dev/null) || have=""
  if [[ $have == "$ver" ]]; then ok "$pkg $ver (already the newest)"; return 0; fi
  if [[ $sum == - ]]; then warn "$repo: GitHub has no checksum for $file, so it was not installed"; return 1; fi
  tmp=$(mktemp -d)
  if ! curl -fsSL --retry 3 -o "$tmp/$file" "$url" || ! echo "$sum  $tmp/$file" | sha256sum -c --status; then
    rm -rf "$tmp"; warn "$repo: the download failed or did not match its checksum"; return 1
  fi
  sudo dnf -y install "$tmp/$file"; local rc=$?
  rm -rf "$tmp"
  (( rc == 0 )) && ok "$pkg $ver from github.com/$repo$([[ -n $have ]] && echo " (was $have)")"
  return $rc
}

# ==========================================================================================
#  Install functions for the "run" apps
# ==========================================================================================

# --- Blender: the newest LTS release from blender.org, in /opt/blender ---------------------
# Fedora's own package follows the newest release instead, and that is not always an LTS.
# Which versions are LTS: Blender's release notes.
BLENDER_DL=https://download.blender.org/release
BLENDER_NOTES=https://developer.blender.org/docs/release_notes/
install_blender_installed() { [[ -x /opt/blender/blender ]]; }
install_blender_desktop() { echo /usr/share/applications/blender.desktop; }
install_blender() {
  local lts file ver have sum tmp
  lts=$(curl -fsSL --max-time 30 "$BLENDER_NOTES" 2>/dev/null | grep -oE '\b[0-9]+\.[0-9]+ LTS' | sort -uV | tail -1)
  lts=${lts% LTS}
  if [[ -z $lts ]]; then warn "could not find out the newest Blender LTS (no internet?): Blender skipped"; return 1; fi
  file=$(curl -fsSL --max-time 30 "$BLENDER_DL/Blender$lts/" 2>/dev/null \
         | grep -oE "blender-${lts//./\\.}\.[0-9]+-linux-x64\.tar\.xz" | sort -uV | tail -1)
  if [[ -z $file ]]; then warn "no Linux download found for Blender $lts LTS: Blender skipped"; return 1; fi
  ver=${file#blender-}; ver=${ver%-linux-x64.tar.xz}
  have=$(timeout 60 /opt/blender/blender --version 2>/dev/null | sed -n 's/^Blender \([0-9.]*\).*/\1/p' | head -1)
  if [[ $have == "$ver" ]]; then
    ok "Blender $ver LTS (already the newest)"
  else
    echo "  ...   downloading Blender $ver LTS (about 400 MB)"
    tmp=$(mktemp -d)
    if ! curl -fL --retry 3 --progress-bar -o "$tmp/$file" "$BLENDER_DL/Blender$lts/$file"; then
      rm -rf "$tmp"; warn "the Blender download failed: Blender skipped"; return 1
    fi
    sum=$(curl -fsSL --max-time 30 "$BLENDER_DL/Blender$lts/blender-$ver.sha256" 2>/dev/null | awk -v f="$file" '$2 == f {print $1}')
    if [[ -z $sum ]] || ! echo "$sum  $tmp/$file" | sha256sum -c --status; then
      rm -rf "$tmp"; warn "the Blender download did not match its checksum: Blender skipped"; return 1
    fi
    # Unpack next to the old version, then swap, so a failure never leaves Blender half-installed
    sudo rm -rf /opt/blender.new /opt/blender.old
    sudo mkdir -p /opt/blender.new
    if ! sudo tar -xJf "$tmp/$file" -C /opt/blender.new --strip-components=1 --no-same-owner; then
      sudo rm -rf /opt/blender.new "$tmp"; warn "could not unpack Blender: Blender skipped"; return 1
    fi
    rm -rf "$tmp"
    [[ -d /opt/blender ]] && sudo mv /opt/blender /opt/blender.old
    sudo mv /opt/blender.new /opt/blender && sudo rm -rf /opt/blender.old
    ok "Blender $ver LTS in /opt/blender$([[ -n $have ]] && echo " (was $have)")"
  fi
  sudo ln -sfn /opt/blender/blender-launcher /usr/local/bin/blender
  sudo install -Dm644 /opt/blender/blender.svg /usr/share/icons/hicolor/scalable/apps/blender.svg
  sudo install -Dm644 /opt/blender/blender-symbolic.svg /usr/share/icons/hicolor/symbolic/apps/blender-symbolic.svg
  # On Wayland, Blender draws no title bar or minimize/maximize/close buttons under Cinnamon.
  # Started through XWayland, Cinnamon draws them as for any other window (no change on X11).
  sed 's|^Exec=blender |Exec=env WAYLAND_DISPLAY= blender |' /opt/blender/blender.desktop \
    | sudo tee /usr/share/applications/blender.desktop >/dev/null
  sudo gtk-update-icon-cache -qtf /usr/share/icons/hicolor &>/dev/null
  sudo update-desktop-database -q /usr/share/applications &>/dev/null
  ok "Blender is in the menu, and 'blender' works in a terminal"
}

# --- Tahoma2D: 2D animation; the newest GitHub release, for your user in ~/.local/share/Tahoma2D
# The project has no .rpm or Flatpak. Its Linux download is a folder with an AppImage and
# "tahomastuff", where Tahoma2D keeps your settings and projects, so it has to be writable (hence
# your home folder). Updates replace the program parts and keep tahomastuff: only new files are
# added to it, nothing of yours is overwritten.
T2D_REPO=tahoma2d/tahoma2d
T2D_ASSET=Tahoma2D-linux-gcc.tar.gz     # the release also has a clang build: Tahoma2D-linux-clang.tar.gz
T2D_DIR=~/.local/share/Tahoma2D
T2D_DESKTOP=~/.local/share/applications/org.tahoma2d.Tahoma2D.desktop
install_tahoma2d_installed() { [[ -x $T2D_DIR/Tahoma2D.AppImage ]]; }
install_tahoma2d_desktop() { echo "$T2D_DESKTOP"; }
install_tahoma2d() {
  local tag url sum have tmp item size
  read -r tag url sum < <(github_asset "$T2D_REPO" "$T2D_ASSET")
  if [[ -z $url ]]; then warn "could not find the newest Tahoma2D (no internet?): Tahoma2D skipped"; return 1; fi
  if [[ $sum == - ]]; then warn "GitHub has no checksum for $T2D_ASSET: Tahoma2D skipped"; return 1; fi
  sudo dnf -y install fuse-libs &>/dev/null     # AppImages need FUSE 2
  have=$(cat "$T2D_DIR/.version" 2>/dev/null)
  if [[ $have == "$tag" ]] && install_tahoma2d_installed; then
    ok "Tahoma2D ${tag#v} (already the newest)"
  else
    echo "  ...   downloading Tahoma2D ${tag#v} (about 500 MB)"
    tmp=$(mktemp -d)
    if ! curl -fL --retry 3 --progress-bar -o "$tmp/t.tar.gz" "$url" || ! echo "$sum  $tmp/t.tar.gz" | sha256sum -c --status; then
      rm -rf "$tmp"; warn "the Tahoma2D download failed or did not match its checksum: Tahoma2D skipped"; return 1
    fi
    if ! tar -xzf "$tmp/t.tar.gz" -C "$tmp" || [[ ! -f $tmp/Tahoma2D/Tahoma2D.AppImage ]]; then
      rm -rf "$tmp"; warn "could not unpack Tahoma2D: Tahoma2D skipped"; return 1
    fi
    mkdir -p "$T2D_DIR"
    for item in "$tmp"/Tahoma2D/*; do
      if [[ ${item##*/} == tahomastuff ]]; then
        cp -r --update=none "$item" "$T2D_DIR/" 2>/dev/null   # add new files, keep yours
      else
        rm -rf "${T2D_DIR:?}/${item##*/}"; mv "$item" "$T2D_DIR/"
      fi
    done
    chmod +x "$T2D_DIR/Tahoma2D.AppImage"
    echo "$tag" >"$T2D_DIR/.version"
    rm -rf "$tmp"
    ok "Tahoma2D ${tag#v} in $T2D_DIR$([[ -n $have ]] && echo " (was ${have#v})")"
  fi
  # Menu entry and icon (the project's own, from the same release)
  for size in 128 256; do
    curl -fsSL --max-time 30 --create-dirs -o ~/.local/share/icons/hicolor/${size}x${size}/apps/org.tahoma2d.Tahoma2D.png \
      "https://raw.githubusercontent.com/$T2D_REPO/$tag/toonz/sources/xdg-data/tahoma2d_logo_$size.png" 2>/dev/null
  done
  mkdir -p "${T2D_DESKTOP%/*}"
  cat >"$T2D_DESKTOP" <<EOF
[Desktop Entry]
Type=Application
Name=Tahoma2D
Comment=2D digital animation and stop motion (webcam/DSLR)
Icon=org.tahoma2d.Tahoma2D
Exec="$T2D_DIR/Tahoma2D.AppImage"
Categories=Graphics;
Terminal=false
EOF
  update-desktop-database -q "${T2D_DESKTOP%/*}" &>/dev/null
  ok "Tahoma2D is in the menu (Graphics)"
}

# --- Visual Studio Code: Microsoft's repository, with signature checks on ------------------
# (Microsoft's ready-made config.repo turns the checks off, so this writes its own.)
install_vscode_installed() { rpm -q code &>/dev/null; }
install_vscode_desktop() { rpm -ql code; }
install_vscode() {
  sudo rpm --import https://packages.microsoft.com/keys/microsoft.asc \
    || { warn "could not get Microsoft's signing key: VS Code skipped"; return 1; }
  sudo tee /etc/yum.repos.d/vscode.repo >/dev/null <<'EOF'
[code]
name=Visual Studio Code
baseurl=https://packages.microsoft.com/yumrepos/vscode
enabled=1
autorefresh=1
type=rpm-md
gpgcheck=1
gpgkey=https://packages.microsoft.com/keys/microsoft.asc
EOF
  if sudo dnf -y install code; then ok "Visual Studio Code ($(rpm -q --qf '%{VERSION}' code))"
  else warn "Visual Studio Code did not install"; return 1; fi
}

# --- Git + GitHub CLI; your name/email for commits; GitHub sign-in at the end of the run ---
# GIT_NAME / GIT_EMAIL are asked for at the start (setup.sh), so a long run never waits halfway.
install_git_installed() { rpm -q git gh &>/dev/null; }
install_git() {
  sudo dnf -y install git gh || { warn "git / GitHub CLI did not install"; return 1; }
  [[ -n ${GIT_NAME:-} ]]  && git config --global user.name "$GIT_NAME"
  [[ -n ${GIT_EMAIL:-} ]] && git config --global user.email "$GIT_EMAIL"
  ok "git $(git --version | awk '{print $3}'), GitHub CLI $(gh --version | awk 'NR==1{print $3}')"
  local who; who=$(git config --global user.name)
  if [[ -n $who ]]; then ok "commits are made as: $who <$(git config --global user.email)>"
  else warn "git has no name/email yet: git config --global user.name \"Your Name\" (and user.email)"; fi
  GITHUB_LOGIN=true   # done by github_login, after everything else, so nothing waits on it
}

# Sign in to GitHub in the browser; git then uses that sign-in for github.com (push, clone ...)
github_login() {
  step "Sign in to GitHub"
  if gh auth status &>/dev/null; then
    ok "already signed in as $(gh api user -q .login 2>/dev/null || echo '?')"
  elif [[ -t 0 && -t 1 ]] && ! $GUI; then
    gh auth login --hostname github.com --git-protocol https --web
  elif $GUI; then
    local log pid code="" n=0
    log=$(mktemp)
    echo | gh auth login --hostname github.com --git-protocol https --web >"$log" 2>&1 &
    pid=$!
    while [[ -z $code ]] && (( n++ < 40 )) && kill -0 "$pid" 2>/dev/null; do
      sleep 0.5; code=$(grep -oE '\b[A-Z0-9]{4}-[A-Z0-9]{4}\b' "$log" | head -1)
    done
    if [[ -n $code ]]; then
      xdg-open https://github.com/login/device &>/dev/null &
      # The window closes by itself once GitHub confirms; Cancel stops the sign-in
      ( tail --pid="$pid" -f /dev/null; echo 100 ) | zenity --progress --pulsate --auto-close \
          --title="Sign in to GitHub" --width=480 \
          --text="GitHub opened in your browser.\n\nEnter this code there (it is already copied):\n\n<span size='x-large' weight='bold'>$code</span>\n\nThis window closes when you are signed in." \
        || kill "$pid" 2>/dev/null
    fi
    wait "$pid" 2>/dev/null
    rm -f "$log"
  fi
  if gh auth status &>/dev/null; then
    gh auth setup-git && ok "signed in as $(gh api user -q .login 2>/dev/null); git uses it for github.com"
  else
    warn "not signed in to GitHub: run  gh auth login  in a terminal"
  fi
}

# --- Go: the newest release from go.dev, in /usr/local/go ------------------------------------
install_go_installed() { [[ -x /usr/local/go/bin/go ]]; }
install_go() {
  local ver file sum have tmp
  read -r ver file sum < <(curl -fsSL --max-time 30 'https://go.dev/dl/?mode=json' 2>/dev/null | python3 -c '
import json, sys
r = json.load(sys.stdin)[0]
f = next(f for f in r["files"] if f["os"] == "linux" and f["arch"] == "amd64" and f["kind"] == "archive")
print(r["version"], f["filename"], f["sha256"])
' 2>/dev/null)
  if [[ -z $file ]]; then warn "could not find the newest Go (no internet?): Go skipped"; return 1; fi
  have=$(/usr/local/go/bin/go env GOVERSION 2>/dev/null)
  if [[ $have == "$ver" ]]; then
    ok "Go ${ver#go} (already the newest)"
  else
    tmp=$(mktemp -d)
    if ! curl -fsSL --retry 3 -o "$tmp/$file" "https://go.dev/dl/$file" || ! echo "$sum  $tmp/$file" | sha256sum -c --status; then
      rm -rf "$tmp"; warn "the Go download failed or did not match its checksum: Go skipped"; return 1
    fi
    sudo rm -rf /usr/local/go.new /usr/local/go.old
    sudo mkdir -p /usr/local/go.new
    if ! sudo tar -xzf "$tmp/$file" -C /usr/local/go.new --strip-components=1 --no-same-owner; then
      sudo rm -rf /usr/local/go.new "$tmp"; warn "could not unpack Go: Go skipped"; return 1
    fi
    rm -rf "$tmp"
    [[ -d /usr/local/go ]] && sudo mv /usr/local/go /usr/local/go.old
    sudo mv /usr/local/go.new /usr/local/go && sudo rm -rf /usr/local/go.old
    ok "Go ${ver#go} in /usr/local/go$([[ -n $have ]] && echo " (was ${have#go})")"
  fi
  sudo tee /etc/profile.d/go.sh >/dev/null <<'EOF'
# Managed by pc-setup/setup.sh: Go (go, gofmt) and the programs you install with "go install"
for d in /usr/local/go/bin "$HOME/go/bin"; do
  case ":$PATH:" in *":$d:"*) ;; *) PATH=$PATH:$d ;; esac
done
EOF
  sudo ln -sfn /usr/local/go/bin/go /usr/local/bin/go
  sudo ln -sfn /usr/local/go/bin/gofmt /usr/local/bin/gofmt
  ok "'go' works in a terminal now; ~/go/bin is on the PATH after the next login"
}

# --- .NET SDKs (C#): Microsoft's install script, all versions side by side in /opt/dotnet ----
# The list offers the newest LTS and the two versions before it. Versions Microsoft no longer
# supports are listed too, but not ticked.
DOTNET_INDEX=https://dotnetcli.blob.core.windows.net/dotnet/release-metadata/releases-index.json
dotnet_apps() {
  local rows v type phase eol def desc
  rows=$(curl -fsSL --max-time 15 "$DOTNET_INDEX" 2>/dev/null | python3 -c '
import json, sys
rel = json.load(sys.stdin)["releases-index"]
i = next(i for i, r in enumerate(rel) if r["release-type"] == "lts" and r["support-phase"] in ("active", "maintenance"))
for r in rel[i:i + 3]:
    print(r["channel-version"], r["release-type"].upper(), r["support-phase"], r.get("eol-date") or "-")
' 2>/dev/null)
  [[ -n $rows ]] || rows=$'10.0 LTS ? -\n9.0 STS ? -\n8.0 LTS ? -'   # offline: the versions of late 2026
  while read -r v type phase eol; do
    case $phase in
      active|maintenance) def=on;  desc="C# and .NET; supported until $eol" ;;
      eol)                def=off; desc="C# and .NET; NO LONGER SUPPORTED since $eol" ;;
      *)                  def=off; desc="C# and .NET" ;;
    esac
    app "dotnet${v%.0}" Development "$def" ".NET ${v%.0} SDK ($type)" "$desc" run install_dotnet "$v"
  done <<<"$rows"
}
install_dotnet_installed() { /opt/dotnet/dotnet --list-sdks 2>/dev/null | grep -q "^${1//./\\.}\."; }
install_dotnet() {  # CHANNEL like 10.0
  local ch=$1 tmp
  sudo dnf -y install libicu krb5-libs openssl-libs zlib &>/dev/null
  tmp=$(mktemp -d)
  if ! curl -fsSL --retry 3 -o "$tmp/dotnet-install.sh" https://dot.net/v1/dotnet-install.sh; then
    rm -rf "$tmp"; warn "could not get Microsoft's .NET install script: .NET $ch skipped"; return 1
  fi
  # Installs (or updates to) the newest SDK of that version; other versions stay
  sudo bash "$tmp/dotnet-install.sh" --channel "$ch" --install-dir /opt/dotnet --no-path >/dev/null
  rm -rf "$tmp"
  if ! install_dotnet_installed "$ch"; then warn ".NET $ch SDK did not install"; return 1; fi
  sudo tee /etc/profile.d/dotnet.sh >/dev/null <<'EOF'
# Managed by pc-setup/setup.sh: .NET SDKs in /opt/dotnet, and the tools you add with "dotnet tool install -g"
export DOTNET_ROOT=/opt/dotnet
for d in /opt/dotnet "$HOME/.dotnet/tools"; do
  case ":$PATH:" in *":$d:"*) ;; *) PATH=$PATH:$d ;; esac
done
EOF
  sudo ln -sfn /opt/dotnet/dotnet /usr/local/bin/dotnet
  ok ".NET SDK $(/opt/dotnet/dotnet --list-sdks | awk -v c="$ch." 'index($1, c) == 1 {v = $1} END {print v}') in /opt/dotnet"
}

# --- Docker: Docker Engine from Docker's own repository (Docker's install guide for Fedora) --
# You can use docker without sudo after the next login. Note that the docker group can do
# anything as root, so only your own account is added.
install_docker_installed() { rpm -q docker-ce &>/dev/null; }
install_docker() {
  local p old=()
  # Older Docker packages and Fedora's own (moby-engine, podman-docker) clash with Docker CE
  for p in docker docker-client docker-client-latest docker-common docker-latest docker-latest-logrotate \
           docker-logrotate docker-selinux docker-engine-selinux docker-engine moby-engine podman-docker; do
    rpm -q "$p" &>/dev/null && old+=("$p")
  done
  if (( ${#old[@]} )); then
    sudo dnf -y remove "${old[@]}" &>/dev/null && ok "removed ${old[*]} (they clash with Docker)"
  fi
  if [[ ! -f /etc/yum.repos.d/docker-ce.repo ]] && ! sudo dnf config-manager addrepo \
       --from-repofile=https://download.docker.com/linux/fedora/docker-ce.repo &>/dev/null; then
    warn "could not add Docker's repository: Docker skipped"; return 1
  fi
  if ! sudo dnf -y install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin; then
    warn "Docker did not install"; return 1
  fi
  sudo systemctl enable --now docker &>/dev/null || warn "Docker is installed but did not start"
  sudo usermod -aG docker "$USER"
  ok "Docker $(rpm -q --qf '%{VERSION}' docker-ce) with Compose; 'docker' without sudo after the next login"
}

# --- Codex: OpenAI's own installer (into ~/.local/bin; it checks every download's SHA-256) ---
install_codex_installed() { [[ -x ~/.local/bin/codex ]] || command -v codex &>/dev/null; }
install_codex() {
  local tmp; tmp=$(mktemp -d)
  if curl -fsSL --retry 3 -o "$tmp/install.sh" https://chatgpt.com/codex/install.sh \
     && CODEX_NON_INTERACTIVE=1 sh "$tmp/install.sh" &>/dev/null && install_codex_installed; then
    ok "Codex $(~/.local/bin/codex --version 2>/dev/null | awk '{print $NF}') (run 'codex' and sign in with ChatGPT)"
  else
    warn "Codex failed to install"; rm -rf "$tmp"; return 1
  fi
  rm -rf "$tmp"
}

# --- OpenCode: the newest GitHub release, checked against GitHub's SHA-256 -----------------
# Put where OpenCode's own installer puts it (~/.opencode/bin), so 'opencode upgrade' works,
# and linked into ~/.local/bin, which is on the PATH, so no shell files are changed.
install_opencode_installed() { [[ -x ~/.opencode/bin/opencode ]]; }
install_opencode() {
  local asset=opencode-linux-x64.tar.gz tag url sum have tmp
  grep -qw avx2 /proc/cpuinfo || asset=opencode-linux-x64-baseline.tar.gz   # build for older CPUs
  read -r tag url sum < <(github_asset anomalyco/opencode "$asset")
  if [[ -z $url || $sum == - ]]; then warn "could not find the newest OpenCode (no internet?): OpenCode skipped"; return 1; fi
  have=$(~/.opencode/bin/opencode --version 2>/dev/null)
  if [[ $have == "${tag#v}" ]]; then
    ok "OpenCode ${tag#v} (already the newest)"
  else
    tmp=$(mktemp -d)
    if ! curl -fsSL --retry 3 -o "$tmp/o.tar.gz" "$url" || ! echo "$sum  $tmp/o.tar.gz" | sha256sum -c --status \
       || ! tar -xzf "$tmp/o.tar.gz" -C "$tmp" || [[ ! -f $tmp/opencode ]]; then
      rm -rf "$tmp"; warn "the OpenCode download failed or did not match its checksum: OpenCode skipped"; return 1
    fi
    install -Dm755 "$tmp/opencode" ~/.opencode/bin/opencode
    rm -rf "$tmp"
    ok "OpenCode ${tag#v} in ~/.opencode/bin$([[ -n $have ]] && echo " (was $have)")"
  fi
  mkdir -p ~/.local/bin && ln -sfn ~/.opencode/bin/opencode ~/.local/bin/opencode
}

# --- Claude Code: Anthropic's installer (it keeps itself up to date) -----------------------
install_claude_installed() { command -v claude &>/dev/null || [[ -x ~/.local/bin/claude ]]; }
install_claude() {
  if install_claude_installed; then ok "Claude Code (installed; it updates itself)"; return 0; fi
  if curl -fsSL https://claude.ai/install.sh | bash &>/dev/null && install_claude_installed; then
    ok "Claude Code"
  else
    warn "Claude Code failed to install"; return 1
  fi
}
