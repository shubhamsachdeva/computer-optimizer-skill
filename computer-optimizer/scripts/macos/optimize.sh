#!/bin/bash
# computer-optimizer / macOS optimizer.  PREVIEW BY DEFAULT - nothing changes without --apply.
#
# Usage:
#   bash optimize.sh --list
#   bash optimize.sh dock-speed window-animations              # preview
#   bash optimize.sh dock-speed window-animations --apply      # do it
#   bash optimize.sh clean-dev-caches --target npm,pip --apply
#   sudo bash optimize.sh low-power --value battery --apply    # actions marked (sudo)
#
# Every applied change is recorded in
#   ~/Library/Application Support/ComputerOptimizer/ledger.tsv
# and can be reversed with undo.sh. Stock /bin/bash 3.2 compatible.

APPLY=0; LIST=0; TARGET=""; VALUE=""; ACTIONS=""
while [ $# -gt 0 ]; do
  case "$1" in
    --apply) APPLY=1 ;;
    --list|-l) LIST=1 ;;
    --target) shift; TARGET="$1" ;;
    --value) shift; VALUE="$1" ;;
    *) ACTIONS="$ACTIONS $1" ;;
  esac
  shift
done

REAL_USER="${SUDO_USER:-$USER}"
if [ -n "$SUDO_USER" ]; then REAL_HOME=$(eval echo "~$SUDO_USER"); else REAL_HOME="$HOME"; fi
REAL_UID=$(id -u "$REAL_USER")
IS_ROOT=0; [ "$(id -u)" -eq 0 ] && IS_ROOT=1
STATE_DIR="$REAL_HOME/Library/Application Support/ComputerOptimizer"
LEDGER="$STATE_DIR/ledger.tsv"
QUAR="$STATE_DIR/quarantine"
mkdir -p "$STATE_DIR" "$QUAR" 2>/dev/null
MODE="PREVIEW"; [ "$APPLY" -eq 1 ] && MODE="APPLY"
ARM=0; [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = "1" ] && ARM=1
MEM_MB=$(( $(sysctl -n hw.memsize) / 1048576 ))
FREED_KB=0
NEED_RESTART_DOCK=0

say()  { echo "[$MODE] $*"; }
note() { echo "  $*"; }
# Run user-scope commands as the logged-in user even under sudo (so defaults land in their domain)
as_user() { if [ "$IS_ROOT" -eq 1 ] && [ -n "$SUDO_USER" ]; then sudo -u "$SUDO_USER" "$@"; else "$@"; fi; }
need_root() {
  if [ "$IS_ROOT" -ne 1 ]; then echo "[SKIPPED] $1 needs sudo: run  sudo bash optimize.sh $1 ${VALUE:+--value $VALUE }${TARGET:+--target $TARGET }--apply  (macOS asks for the password - the user types it)"; return 1; fi
  return 0
}
new_id() { printf '%08x' $(( ( $(date +%s) * 1000 + RANDOM ) % 4294967296 )); }
# ledger line: id \t time \t action \t reversible(1/0) \t type \t f1 \t f2 \t f3 \t f4 \t f5
ledger() {
  local id; id=$(new_id)
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$id" "$(date +%Y-%m-%dT%H:%M:%S)" "$1" "$2" "$3" "$4" "$5" "$6" "$7" "$8" >> "$LEDGER"
  [ "$IS_ROOT" -eq 1 ] && [ -n "$SUDO_USER" ] && chown "$SUDO_USER" "$LEDGER" 2>/dev/null
  if [ "$2" = "1" ]; then note "logged change $id"; else note "logged $id (not reversible)"; fi
}
size_kb() { if [ -e "$1" ]; then du -sxk "$1" 2>/dev/null | awk '{print $1}'; else echo 0; fi; }
human() { awk -v k="$1" 'BEGIN{ if (k>1048576) printf "%.1f GB", k/1048576; else printf "%d MB", k/1024 }'; }

# defaults with before-state capture. type: bool|int|float|string
set_default() { # action domain key type value
  local act="$1" dom="$2" key="$3" typ="$4" val="$5" old oldtype existed=1
  old=$(as_user defaults read "$dom" "$key" 2>/dev/null) || existed=0
  oldtype=$(as_user defaults read-type "$dom" "$key" 2>/dev/null | awk '{print $3}')
  say "defaults $dom $key: $( [ $existed -eq 1 ] && echo "$old" || echo '(unset)' ) -> $val"
  [ "$APPLY" -eq 1 ] || return 0
  as_user defaults write "$dom" "$key" "-$typ" "$val"
  ledger "$act" 1 defaults "$dom" "$key" "$existed" "$oldtype" "$old"
}
# pmset with before-state capture. scope: -a|-b|-c
set_pmset() { # action scope key value
  local act="$1" scope="$2" key="$3" val="$4" section old
  case "$scope" in -b) section="Battery Power" ;; -c) section="AC Power" ;; *) section="" ;; esac
  if [ -n "$section" ]; then
    old=$(pmset -g custom 2>/dev/null | awk -v s="$section:" -v k="$key" '$0 ~ s {f=1; next} /Power:$/ {f=0} f && $1==k {print $2; exit}')
  else
    old=$(pmset -g 2>/dev/null | awk -v k="$key" '$1==k {print $2; exit}')
  fi
  if [ -z "$old" ]; then note "pmset key '$key' not supported on this Mac - skipped"; return 0; fi
  say "pmset $scope $key: $old -> $val"
  [ "$APPLY" -eq 1 ] || return 0
  pmset "$scope" "$key" "$val" && ledger "$act" 1 pmset "$scope" "$key" "$old" "" ""
}
delete_contents() { # path label
  local p="$1" kb
  [ -d "$p" ] || return 0
  kb=$(size_kb "$p")
  say "delete contents of $p ($(human "$kb"))"
  [ "$APPLY" -eq 1 ] || return 0
  find "$p" -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null
  FREED_KB=$((FREED_KB + kb - $(size_kb "$p")))
}

list_actions() {
cat <<'EOF'
Actions (preview by default; add --apply to change anything). (sudo) = run with sudo.

 Speed / feel
  dock-speed              Instant Dock auto-hide, faster Mission Control, no launch bounce (reversible)
  window-animations       Disable window open/resize animations (reversible)
  metal-hud --value on|off  Metal performance HUD for measuring game FPS (Apple silicon)
  launchagent-disable --target <label>   Stop a third-party launch agent/daemon and move its plist to quarantine (reversible; /Library needs sudo)
  launchagent-enable  --target <label>   Restore a quarantined agent
  spotlight-rebuild       (sudo) Rebuild the Spotlight index when mds/corespotlightd never settles
  spotlight-off-volume --target /Volumes/X  (sudo) Stop indexing an external/backup volume (reversible)

 Storage
  clean-user-caches --target <folder names in ~/Library/Caches, comma-separated>   (quit those apps first)
  clean-xcode             DerivedData, unavailable simulators, old iOS DeviceSupport (keeps Archives)
  clean-brew              brew cleanup --prune=all -s ; brew autoremove
  clean-dev-caches --target npm,pnpm,yarn,pip,uv,conda,gradle
  clean-docker            Remove dangling images + build cache (never volumes)
  thin-snapshots          (sudo) Delete all but the newest Time Machine local snapshot (irreversible; backups unaffected)
  empty-trash             Permanently empty ~/.Trash (irreversible - confirm with the user)
  tm-exclude --target <path>  Exclude a regenerable folder (node_modules root, VMs, caches) from Time Machine (reversible)

 Power / battery / GPU
  low-power --value battery|always|off   (sudo) Low Power Mode policy (reversible)
  high-power --value ac|off              (sudo) High Power Mode on AC for supported MacBook Pro/Mac Studio/mini (reversible)
  powernap-battery-off    (sudo) Disable Power Nap on battery (reversible)
  gpu-switch --value auto|integrated|discrete  (sudo) Intel MacBook Pro with AMD dGPU only (reversible)
  llm-gpu-memory --value <MB>   (sudo) Raise GPU wired-memory cap for local LLMs until reboot. RISKY - read references/macos.md first

 Misc
  self-test               Write test keys to the com.computeroptimizer.selftest domain to verify ledger/undo
EOF
echo; echo "Ledger: $LEDGER   Undo: bash undo.sh --list"
}

if [ "$LIST" -eq 1 ] || [ -z "$ACTIONS" ]; then list_actions; exit 0; fi

echo "ComputerOptimizer optimize.sh | mode: $MODE | root: $IS_ROOT | user: $REAL_USER | apple-silicon: $ARM"
[ "$APPLY" -eq 0 ] && echo "Nothing will be changed. Re-run with --apply after the user approves."

targets() { echo "$TARGET" | tr ',' '\n' | sed 's/^ *//;s/ *$//' | grep -v '^$'; }

run_action() {
  local a="$1"
  echo; echo "=== $a ==="
  case "$a" in

  dock-speed)
    set_default "$a" com.apple.dock autohide-delay float 0
    set_default "$a" com.apple.dock autohide-time-modifier float 0.15
    set_default "$a" com.apple.dock launchanim bool false
    set_default "$a" com.apple.dock mineffect string scale
    set_default "$a" com.apple.dock expose-animation-duration float 0.1
    NEED_RESTART_DOCK=1 ;;

  window-animations)
    set_default "$a" NSGlobalDomain NSAutomaticWindowAnimationsEnabled bool false
    set_default "$a" NSGlobalDomain NSWindowResizeTime float 0.001
    note "Takes effect in apps after they are relaunched." ;;

  metal-hud)
    [ "$ARM" -eq 1 ] || { note "Skipped: the Metal HUD can crash GPU processes on Intel Macs running Tahoe."; return; }
    if [ "$VALUE" = "off" ]; then set_default "$a" NSGlobalDomain MetalForceHudEnabled bool false
    else set_default "$a" NSGlobalDomain MetalForceHudEnabled bool true; note "Relaunch the game; turn off with --value off when done measuring."; fi ;;

  launchagent-disable)
    [ -n "$TARGET" ] || { note "--target <label> required (see diagnose.sh output)"; return; }
    targets | while read -r label; do
      case "$label" in com.apple.*) note "REFUSED $label: Apple system job."; continue ;; esac
      found=""
      for d in "$REAL_HOME/Library/LaunchAgents" "/Library/LaunchAgents" "/Library/LaunchDaemons"; do
        [ -f "$d/$label.plist" ] && found="$d/$label.plist" && break
      done
      [ -n "$found" ] || { note "no plist named $label.plist found"; continue; }
      case "$found" in
        "$REAL_HOME"/*) domain="gui/$REAL_UID" ;;
        /Library/LaunchAgents/*) domain="gui/$REAL_UID"; need_root "$a" || continue ;;
        *) domain="system"; need_root "$a" || continue ;;
      esac
      say "launchctl bootout $domain/$label ; move $found -> quarantine"
      [ "$APPLY" -eq 1 ] || continue
      launchctl bootout "$domain/$label" 2>/dev/null || as_user launchctl bootout "$domain/$label" 2>/dev/null
      mv "$found" "$QUAR/" && ledger "$a" 1 launchagent "$found" "$QUAR/$label.plist" "$domain" "$label"
    done ;;

  launchagent-enable)
    targets | while read -r label; do
      q="$QUAR/$label.plist"
      [ -f "$q" ] || { note "$label is not in quarantine"; continue; }
      note "Use: bash undo.sh --list  and undo the matching launchagent-disable entry (restores the exact original path)."
    done ;;

  spotlight-rebuild)
    need_root "$a" || return
    say "mdutil -E /  (index rebuilds over the next hours - keep the Mac plugged in; search is incomplete until done)"
    [ "$APPLY" -eq 1 ] && mdutil -E / && ledger "$a" 0 none "" "" "" "" "" ;;

  spotlight-off-volume)
    need_root "$a" || return
    targets | while read -r vol; do
      case "$vol" in /Volumes/*) ;; *) note "REFUSED $vol: only external volumes under /Volumes (use Spotlight > Search Privacy for folders)."; continue ;; esac
      say "mdutil -i off $vol"
      [ "$APPLY" -eq 1 ] && mdutil -i off "$vol" >/dev/null && ledger "$a" 1 cmd "mdutil -i on '$vol'" "" "" "" ""
    done ;;

  clean-user-caches)
    if [ -z "$TARGET" ]; then
      note "Largest folders in ~/Library/Caches (pass the ones to clear with --target, after quitting those apps):"
      du -sk "$REAL_HOME"/Library/Caches/* 2>/dev/null | sort -rn | head -12 | while read -r kb p; do note "  $(human "$kb")  $(basename "$p")"; done
      return
    fi
    # here-doc instead of a pipe so FREED_KB updates survive (no subshell)
    while read -r name; do
      [ -n "$name" ] || continue
      case "$name" in */*|..|.) note "REFUSED '$name': give a folder name inside ~/Library/Caches"; continue ;; esac
      delete_contents "$REAL_HOME/Library/Caches/$name"
    done <<EOF
$(targets)
EOF
    [ "$APPLY" -eq 1 ] && ledger "$a" 0 none "$TARGET" "" "" "" "" ;;

  clean-xcode)
    delete_contents "$REAL_HOME/Library/Developer/Xcode/DerivedData"
    if command -v xcrun >/dev/null 2>&1; then
      say "xcrun simctl delete unavailable"
      [ "$APPLY" -eq 1 ] && as_user xcrun simctl delete unavailable 2>/dev/null
    fi
    DS="$REAL_HOME/Library/Developer/Xcode/iOS DeviceSupport"
    if [ -d "$DS" ]; then
      # keep the two newest device-support folders; older ones are re-created when that device connects
      ls -1t "$DS" 2>/dev/null | tail -n +3 | while read -r old; do
        kb=$(size_kb "$DS/$old"); say "remove old DeviceSupport '$old' ($(human "$kb"))"
        [ "$APPLY" -eq 1 ] && rm -rf "${DS:?}/$old"
      done
    fi
    note "Xcode Archives are kept on purpose (they hold dSYMs for shipped builds) - review them in Xcode > Organizer."
    [ "$APPLY" -eq 1 ] && ledger "$a" 0 none "" "" "" "" "" ;;

  clean-brew)
    command -v brew >/dev/null 2>&1 || { note "Homebrew not installed"; return; }
    say "brew cleanup --prune=all -s ; brew autoremove"
    if [ "$APPLY" -eq 1 ]; then as_user brew cleanup --prune=all -s 2>&1 | tail -2; as_user brew autoremove 2>&1 | tail -2; ledger "$a" 0 none "" "" "" "" ""; fi ;;

  clean-dev-caches)
    [ -n "$TARGET" ] || { note "--target required: npm,pnpm,yarn,pip,uv,conda,gradle"; return; }
    targets | while read -r t; do
      case "$t" in
        npm)    c="npm cache clean --force" ;;
        pnpm)   c="pnpm store prune" ;;
        yarn)   c="yarn cache clean" ;;
        pip)    c="pip3 cache purge" ;;
        uv)     c="uv cache clean" ;;
        conda)  c="conda clean --all -y" ;;
        gradle) delete_contents "$REAL_HOME/.gradle/caches"; continue ;;
        *) note "unknown cache '$t'"; continue ;;
      esac
      command -v "${c%% *}" >/dev/null 2>&1 || { note "$t not installed - skipped"; continue; }
      say "$c"
      [ "$APPLY" -eq 1 ] && as_user $c 2>&1 | tail -2
    done
    [ "$APPLY" -eq 1 ] && ledger "$a" 0 none "$TARGET" "" "" "" "" ;;

  clean-docker)
    command -v docker >/dev/null 2>&1 || { note "docker not installed"; return; }
    as_user docker system df 2>/dev/null | sed 's/^/  /'
    say "docker image prune -f ; docker builder prune -f   (volumes and tagged images are kept)"
    if [ "$APPLY" -eq 1 ]; then as_user docker image prune -f 2>&1 | tail -1; as_user docker builder prune -f 2>&1 | tail -1; ledger "$a" 0 none "" "" "" "" ""; fi
    note "Docker.raw does not shrink by itself; Docker Desktop > Troubleshoot > Clean/Purge data reclaims it (deletes ALL images)." ;;

  thin-snapshots)
    need_root "$a" || return
    snaps=$(tmutil listlocalsnapshotdates / 2>/dev/null | grep -E '^[0-9]{4}-' )
    n=$(echo "$snaps" | grep -c .)
    [ "$n" -le 1 ] && { note "$n local snapshot(s) - nothing to thin"; return; }
    echo "$snaps" | sed '$d' | while read -r d; do
      say "tmutil deletelocalsnapshots $d"
      [ "$APPLY" -eq 1 ] && tmutil deletelocalsnapshots "$d" >/dev/null
    done
    note "Keeping newest snapshot $(echo "$snaps" | tail -1). Freed space can take a few minutes to show."
    [ "$APPLY" -eq 1 ] && ledger "$a" 0 none "" "" "" "" "" ;;

  empty-trash)
    kb=$(size_kb "$REAL_HOME/.Trash")
    say "permanently delete ~/.Trash contents ($(human "$kb"))"
    if [ "$APPLY" -eq 1 ]; then
      if ls "$REAL_HOME/.Trash" >/dev/null 2>&1; then find "$REAL_HOME/.Trash" -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null
      else as_user osascript -e 'tell application "Finder" to empty trash' 2>/dev/null; fi
      FREED_KB=$((FREED_KB + kb)); ledger "$a" 0 none "" "" "" "" ""
    fi ;;

  tm-exclude)
    targets | while read -r p; do
      [ -e "$p" ] || { note "not found: $p"; continue; }
      say "tmutil addexclusion '$p'"
      [ "$APPLY" -eq 1 ] && as_user tmutil addexclusion "$p" && ledger "$a" 1 cmd "tmutil removeexclusion '$p'" "" "" "" ""
    done ;;

  low-power)
    need_root "$a" || return
    key=lowpowermode; on=1
    pmset -g 2>/dev/null | grep -q '^ *powermode' && { key=powermode; on=1; }
    case "$VALUE" in
      battery) set_pmset "$a" -b "$key" "$on"; set_pmset "$a" -c "$key" 0 ;;
      always)  set_pmset "$a" -b "$key" "$on"; set_pmset "$a" -c "$key" "$on" ;;
      off)     set_pmset "$a" -b "$key" 0; set_pmset "$a" -c "$key" 0 ;;
      *) note "--value battery|always|off required" ;;
    esac ;;

  high-power)
    need_root "$a" || return
    pmset -g 2>/dev/null | grep -q '^ *powermode' || { note "This Mac has no High Power Mode (powermode key absent)."; return; }
    case "$VALUE" in
      ac)  set_pmset "$a" -c powermode 2 ;;
      off) set_pmset "$a" -c powermode 0 ;;
      *) note "--value ac|off required" ;;
    esac
    note "Only MacBook Pro (Max chips 2021+, Pro/Max 2024+), Mac mini M4 Pro and Mac Studio 2026 support High Power Mode; elsewhere the setting is ignored." ;;

  powernap-battery-off)
    need_root "$a" || return
    set_pmset "$a" -b powernap 0 ;;

  gpu-switch)
    need_root "$a" || return
    [ "$ARM" -eq 0 ] || { note "Apple silicon has one integrated GPU - not applicable."; return; }
    case "$VALUE" in auto) v=2 ;; integrated) v=0 ;; discrete) v=1 ;; *) note "--value auto|integrated|discrete"; return ;; esac
    set_pmset "$a" -a gpuswitch "$v"
    note "External displays always force the discrete GPU. Community-documented setting; verify with pmset -g." ;;

  llm-gpu-memory)
    need_root "$a" || return
    [ "$ARM" -eq 1 ] || { note "Apple silicon only."; return; }
    case "$VALUE" in ''|*[!0-9]*) note "--value <MB> required, e.g. $((MEM_MB - 12288))"; return ;; esac
    max=$((MEM_MB - 8192))
    if [ "$VALUE" -gt "$max" ]; then note "REFUSED: $VALUE MB leaves under 8 GB for macOS (max allowed here: $max MB). Wired memory cannot be swapped - going higher risks freezes and kernel panics."; return; fi
    old=$(sysctl -n iogpu.wired_limit_mb 2>/dev/null)
    [ -n "$old" ] || { note "iogpu.wired_limit_mb not available on this macOS version."; return; }
    say "sysctl iogpu.wired_limit_mb: $old -> $VALUE  (resets at reboot; 0 = default)"
    [ "$APPLY" -eq 1 ] && sysctl -w iogpu.wired_limit_mb="$VALUE" >/dev/null && ledger "$a" 1 sysctl iogpu.wired_limit_mb "$old" "" "" "" ;;

  self-test)
    set_default "$a" com.computeroptimizer.selftest IntValue int 42
    set_default "$a" com.computeroptimizer.selftest BoolValue bool true
    set_default "$a" com.computeroptimizer.selftest StrValue string hello
    [ "$APPLY" -eq 1 ] && note "now run: bash undo.sh --last 3 --apply   (the selftest keys should disappear)" ;;

  *) echo "Unknown action '$a' - use --list" ;;
  esac
}

for a in $ACTIONS; do run_action "$a"; done

echo
if [ "$NEED_RESTART_DOCK" -eq 1 ] && [ "$APPLY" -eq 1 ]; then as_user killall Dock 2>/dev/null; echo "Dock restarted."; fi
[ "$FREED_KB" -gt 0 ] && echo "Total freed: $(human "$FREED_KB")"
[ "$APPLY" -eq 1 ] && echo "Undo any change: bash undo.sh --list   (ledger: $LEDGER)"
exit 0
