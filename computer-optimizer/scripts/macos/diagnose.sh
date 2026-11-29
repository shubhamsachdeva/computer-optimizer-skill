#!/bin/bash
# computer-optimizer / macOS diagnostic  (READ-ONLY: changes nothing)
#
# Usage:   bash diagnose.sh            # standard scan (~20-60 s)
#          bash diagnose.sh --quick    # skip folder sizes
#          bash diagnose.sh --deep     # also size every top-level folder in ~ and ~/Library
#          sudo bash diagnose.sh       # adds login/background item inventory and thermal data
#
# Works with the stock /bin/bash 3.2 on macOS 12+ (Intel and Apple silicon).
# Output: a human-readable report on stdout (paste this into the chat) and a copy in
#         ~/Library/Application Support/ComputerOptimizer/

QUICK=0; DEEP=0
for a in "$@"; do
  case "$a" in
    --quick) QUICK=1 ;;
    --deep)  DEEP=1 ;;
  esac
done

# When run with sudo, measure the real user's home, not root's.
REAL_USER="${SUDO_USER:-$USER}"
if [ -n "$SUDO_USER" ]; then REAL_HOME=$(eval echo "~$SUDO_USER"); else REAL_HOME="$HOME"; fi
IS_ROOT=0; [ "$(id -u)" -eq 0 ] && IS_ROOT=1

STATE_DIR="$REAL_HOME/Library/Application Support/ComputerOptimizer"
mkdir -p "$STATE_DIR" 2>/dev/null
STAMP=$(date +%Y%m%d-%H%M%S)
OUT="$STATE_DIR/diagnose-$STAMP.txt"
FIND_FILE=$(mktemp -t co_findings)
SKIP_FILE=$(mktemp -t co_skipped)
trap 'rm -f "$FIND_FILE" "$SKIP_FILE"' EXIT
START_TS=$(date +%s)

finding() { # severity area message action
  printf '%s|%s|%s|%s\n' "$1" "$2" "$3" "$4" >> "$FIND_FILE"
}
skipped() { echo "$1" >> "$SKIP_FILE"; }
# size of a path in MB (0 if missing); -x stays on one filesystem
mb() { if [ -e "$1" ]; then du -sxk "$1" 2>/dev/null | awk '{printf "%d", $1/1024}'; else echo 0; fi; }
num() { case "$1" in ''|*[!0-9]*) echo 0 ;; *) echo "$1" ;; esac; }

{
echo "=== COMPUTER OPTIMIZER - macOS DIAGNOSTIC (read-only) ==="

# ------------------------------------------------------------------ OS / hardware
PRODUCT=$(sw_vers -productVersion 2>/dev/null)
BUILD=$(sw_vers -buildVersion 2>/dev/null)
MAJOR=${PRODUCT%%.*}
ARCH=$(uname -m)
# If this shell runs under Rosetta, uname says x86_64 on Apple silicon - check the real CPU.
TRANSLATED=$(sysctl -n sysctl.proc_translated 2>/dev/null)
ARM64_CAP=$(sysctl -n hw.optional.arm64 2>/dev/null)
if [ "$ARM64_CAP" = "1" ]; then CHIP_FAMILY="apple-silicon"; else CHIP_FAMILY="intel"; fi
MODEL=$(sysctl -n hw.model 2>/dev/null)
CPU=$(sysctl -n machdep.cpu.brand_string 2>/dev/null)
NCPU=$(sysctl -n hw.ncpu 2>/dev/null)
PCORES=$(sysctl -n hw.perflevel0.physicalcpu 2>/dev/null)
ECORES=$(sysctl -n hw.perflevel1.physicalcpu 2>/dev/null)
MEM_BYTES=$(num "$(sysctl -n hw.memsize 2>/dev/null)")
MEM_GB=$((MEM_BYTES / 1073741824))
HW=$(system_profiler SPHardwareDataType 2>/dev/null)
MODEL_NAME=$(echo "$HW" | awk -F': ' '/Model Name/{print $2; exit}')
MODEL_ID=$(echo "$HW" | awk -F': ' '/Model Identifier/{print $2; exit}')
MODEL_NUM=$(echo "$HW" | awk -F': ' '/Model Number/{print $2; exit}')
IS_LAPTOP=0; echo "$MODEL_NAME" | grep -qi 'book' && IS_LAPTOP=1
BOOT_EPOCH=$(sysctl -n kern.boottime 2>/dev/null | sed -E 's/.*sec = ([0-9]+).*/\1/')
UPTIME_D=0; [ -n "$BOOT_EPOCH" ] && UPTIME_D=$(( ( $(date +%s) - BOOT_EPOCH ) / 86400 ))

pmset -g batt 2>/dev/null | grep -q "Battery Power" && echo "!!! SCANNED ON BATTERY: power, thermal and GPU results are provisional. Plug in and re-run for performance conclusions. !!!"
echo "macOS $PRODUCT ($BUILD) | chip family: $CHIP_FAMILY | shell arch: $ARCH (rosetta-translated: ${TRANSLATED:-0}) | root: $IS_ROOT | uptime ${UPTIME_D} d"
echo "Model: $MODEL_NAME ($MODEL_ID, $MODEL_NUM) | laptop: $IS_LAPTOP"
echo "CPU: $CPU | ${NCPU} threads | P-cores ${PCORES:-n/a} E-cores ${ECORES:-n/a} | RAM ${MEM_GB} GB"

[ "$TRANSLATED" = "1" ] && finding medium os "This Terminal is running under Rosetta (Intel emulation). Re-open Terminal natively so tools like Homebrew install the faster Apple-silicon builds." "guide:native-terminal"
if [ "$CHIP_FAMILY" = "intel" ] && [ "$(num "$MAJOR")" -ge 26 ]; then
  finding info os "Intel Mac on macOS $PRODUCT: Tahoe 26 is the final macOS for Intel Macs. Security updates continue for a while; plan hardware accordingly." ""
fi
[ "$UPTIME_D" -gt 14 ] && finding low os "Uptime is ${UPTIME_D} days. A restart clears leaked memory in long-running apps and finishes pending updates." "guide:restart"

SIP=$(csrutil status 2>/dev/null)
echo "$SIP" | grep -qi disabled && finding high security "System Integrity Protection is DISABLED. It gives no performance benefit and removes core malware protection. Re-enable from Recovery (csrutil enable)." "guide:sip"
GK=$(spctl --status 2>/dev/null)
echo "$GK" | grep -qi disabled && finding high security "Gatekeeper is disabled (spctl --master-disable). Re-enable it: sudo spctl --master-enable." "guide:gatekeeper"
FV=$(fdesetup status 2>/dev/null)
echo "Security: SIP: ${SIP##*: } | Gatekeeper: $GK | $FV"

# ------------------------------------------------------------------ Memory
PRESSURE_FREE=$(memory_pressure 2>/dev/null | awk -F': ' '/System-wide memory free percentage/{gsub("%","",$2); print $2}')
SWAP=$(sysctl -n vm.swapusage 2>/dev/null)
SWAP_USED_MB=$(echo "$SWAP" | sed -E 's/.*used = ([0-9.]+)M.*/\1/' | cut -d. -f1)
PAGESIZE=$(num "$(sysctl -n hw.pagesize 2>/dev/null)")
VM1=$(vm_stat 2>/dev/null)
SWAPOUTS1=$(echo "$VM1" | awk '/Swapouts/{gsub("\\.","",$2); print $2}')
COMPRESSED_PAGES=$(echo "$VM1" | awk '/occupied by compressor/{gsub("\\.","",$5); print $5}')
COMPRESSED_MB=$(( $(num "$COMPRESSED_PAGES") * PAGESIZE / 1048576 ))
sleep 5
SWAPOUTS2=$(vm_stat 2>/dev/null | awk '/Swapouts/{gsub("\\.","",$2); print $2}')
SWAPOUT_RATE=$(( ( $(num "$SWAPOUTS2") - $(num "$SWAPOUTS1") ) / 5 ))
echo "Memory: free-pressure ${PRESSURE_FREE:-?}% | swap: $SWAP | compressed ${COMPRESSED_MB} MB | swapouts/s (5 s sample) $SWAPOUT_RATE"

PF=$(num "$PRESSURE_FREE")
if [ -n "$PRESSURE_FREE" ] && [ "$PF" -lt 15 ]; then
  finding high memory "Memory free percentage is ${PF}% - macOS is under real memory pressure (yellow/red). Quit or replace the biggest apps below, or the workload needs more RAM." "memory-review"
elif [ "$SWAPOUT_RATE" -gt 50 ]; then
  finding medium memory "macOS is actively writing memory to swap (${SWAPOUT_RATE} pages/s). That is what makes app switching lag." "memory-review"
fi
[ "$(num "$SWAP_USED_MB")" -gt $((MEM_GB * 1024)) ] && finding medium memory "Swap in use (${SWAP_USED_MB} MB) exceeds installed RAM. A restart resets it; if it regrows quickly, the workload needs more memory." "memory-review"
[ "$MEM_GB" -le 8 ] && finding info memory "${MEM_GB} GB unified memory: fine for office/browsing, tight for heavy browsers + Electron apps, creative work or local AI. Favour Safari and web versions of chat apps." ""

echo "Top memory users (MB, helpers grouped by app):"
ps -axo rss=,comm= 2>/dev/null | awk '
  { rss=$1; $1=""; sub(/^ /,""); path=$0;
    app=path
    if (match(path, /[^\/]+\.app\//)) { app=substr(path, RSTART, RLENGTH-1) } else { n=split(path, p, "/"); app=p[n] }
    sum[app]+=rss; cnt[app]++ }
  END { for (a in sum) printf "%d\t%d\t%s\n", sum[a]/1024, cnt[a], a }' | sort -rn | head -15 | awk -F'\t' '{printf "  %6d MB  x%-3d %s\n", $1, $2, $3}'
BROWSER_MB=$(ps -axo rss=,comm= 2>/dev/null | awk '/Google Chrome|Safari|WebKit|firefox|Brave|Microsoft Edge|Arc\.app|Opera|Vivaldi/{s+=$1} END{printf "%d", s/1024}')
if [ "$MEM_BYTES" -gt 0 ] && [ "$BROWSER_MB" -gt $((MEM_GB * 1024 * 30 / 100)) ]; then
  finding medium memory "Browsers use ~${BROWSER_MB} MB (over 30% of RAM). Turn on Chrome Memory Saver / close tab hoards / prune extensions." "guide:browser-memory"
fi
ELECTRON=$(ps -axo comm= 2>/dev/null | grep -E 'Helper \(Renderer\)' | sed -E 's#.*/([^/]+)\.app/.*#\1#' | sort -u | tr '\n' ',' | sed 's/,$//')
[ -n "$ELECTRON" ] && echo "Chromium/Electron apps running: $ELECTRON"

# ------------------------------------------------------------------ GPU / displays
DISP=$(system_profiler SPDisplaysDataType 2>/dev/null)
echo "GPU/Displays:"
echo "$DISP" | grep -E 'Chipset Model|Total Number of Cores|VRAM|Metal|Resolution|UI Looks like|Refresh|Display Type|Main Display|Connection Type' | sed 's/^ */  /'
NDISP=$(echo "$DISP" | grep -c 'Resolution:')
WIRED_LIMIT=$(sysctl -n iogpu.wired_limit_mb 2>/dev/null)
[ -n "$WIRED_LIMIT" ] && echo "  iogpu.wired_limit_mb = $WIRED_LIMIT (0 = macOS default, ~65-75% of RAM usable by GPU)"
if [ "$CHIP_FAMILY" = "intel" ]; then
  GPUSWITCH=$(pmset -g 2>/dev/null | awk '/gpuswitch/{print $2}')
  [ -n "$GPUSWITCH" ] && echo "  gpuswitch = $GPUSWITCH (0 integrated, 1 discrete, 2 automatic)"
fi
[ "$NDISP" -ge 3 ] && finding low gpu "${NDISP} displays connected. Each scaled high-res display adds WindowServer/GPU load; disconnect idle ones on older Macs." ""

# ------------------------------------------------------------------ Storage
echo "Storage:"
df -H / 2>/dev/null | awk 'NR==2{printf "  / : size %s, used %s, avail %s (%s used)\n", $2, $3, $4, $5}'
AVAIL_KB=$(df -k / 2>/dev/null | awk 'NR==2{print $4}')
TOTAL_KB=$(df -k / 2>/dev/null | awk 'NR==2{print $2}')
FREE_PCT=$(( $(num "$AVAIL_KB") * 100 / ( $(num "$TOTAL_KB") + 1 ) ))
AVAIL_GB=$(( $(num "$AVAIL_KB") / 1048576 ))
DINFO=$(diskutil info / 2>/dev/null)
echo "$DINFO" | grep -Ei 'Container Free Space|Purgeable|Solid State|File System Personality|SMART Status' | sed 's/^ */  /'
SMART=$(echo "$DINFO" | awk -F': *' '/SMART Status/{print $2}')
if [ "$FREE_PCT" -lt 10 ] || [ "$AVAIL_GB" -lt 20 ]; then
  finding high storage "Only ${AVAIL_GB} GB (${FREE_PCT}%) free. Below ~10-15% / 20 GB, updates fail, swap and snapshots get squeezed and the Mac slows." "storage-cleanup"
elif [ "$FREE_PCT" -lt 20 ]; then
  finding medium storage "${AVAIL_GB} GB (${FREE_PCT}%) free - getting tight." "storage-cleanup"
fi
case "$SMART" in Verified|"") ;; *) finding high storage "Internal disk SMART status is '$SMART'. Back up immediately." "guide:backup-now" ;; esac
command -v smartctl >/dev/null 2>&1 && smartctl -a disk0 2>/dev/null | grep -Ei 'Percentage Used|Data Units Written|Available Spare:|Temperature:' | sed 's/^/  smart: /'

SNAPS=$(tmutil listlocalsnapshots / 2>/dev/null | grep -c 'com.apple')
OTHER_SNAPS=$(diskutil apfs listSnapshots / 2>/dev/null | grep -c 'Name:')
echo "  Local snapshots: Time Machine $SNAPS, all APFS snapshots on / $OTHER_SNAPS"
[ "$OTHER_SNAPS" -gt $((SNAPS + 2)) ] && finding medium storage "There are $OTHER_SNAPS APFS snapshots but only $SNAPS from Time Machine - third-party backup apps may be holding space. Review in Disk Utility > View > Show APFS Snapshots." "guide:snapshots"

TM_LATEST=$(tmutil latestbackup 2>/dev/null | tail -1)
TM_DEST=$(tmutil destinationinfo 2>/dev/null | awk -F': ' '/^Name/{print $2; exit}')
echo "  Time Machine: destination '${TM_DEST:-none}' | latest: ${TM_LATEST:-none/unknown}"
[ -z "$TM_DEST" ] && finding medium safety "No Time Machine destination configured. Set up a backup before deleting anything big." "guide:backup-now"

if [ "$QUICK" -eq 0 ]; then
  H="$REAL_HOME"
  echo "Sizes (MB):"
  # name|path  (only printed if > 0)
  while IFS='|' read -r name path; do
    s=$(mb "$path"); [ "$s" -gt 0 ] && printf "  %-28s %8s  %s\n" "$name" "$s" "$path"
  done <<EOF
user_caches|$H/Library/Caches
trash|$H/.Trash
downloads|$H/Downloads
xcode_derived_data|$H/Library/Developer/Xcode/DerivedData
xcode_archives|$H/Library/Developer/Xcode/Archives
xcode_device_support|$H/Library/Developer/Xcode/iOS DeviceSupport
simulators|$H/Library/Developer/CoreSimulator
docker_desktop|$H/Library/Containers/com.docker.docker/Data/vms
orbstack|$H/.orbstack
homebrew_cache|$H/Library/Caches/Homebrew
npm_cache|$H/.npm
pnpm_store|$H/Library/pnpm/store
yarn_cache|$H/Library/Caches/Yarn
pip_cache|$H/Library/Caches/pip
uv_cache|$H/.cache/uv
conda_pkgs|$H/miniconda3/pkgs
gradle_caches|$H/.gradle/caches
android_avd|$H/.android/avd
ollama_models|$H/.ollama/models
huggingface_hub|$H/.cache/huggingface
lmstudio_models|$H/.lmstudio/models
ios_backups|$H/Library/Application Support/MobileSync/Backup
mail_downloads|$H/Library/Containers/com.apple.mail/Data/Library/Mail Downloads
messages_attachments|$H/Library/Messages/Attachments
logic_garageband_sounds|/Library/Application Support/GarageBand
adobe_media_cache|$H/Library/Application Support/Adobe/Common/Media Cache Files
final_cut_libraries_hint|$H/Movies
EOF
  DERIVED=$(mb "$H/Library/Developer/Xcode/DerivedData"); [ "$DERIVED" -gt 5120 ] && finding medium storage "Xcode DerivedData is $((DERIVED/1024)) GB - safe to delete, rebuilds on next build." "clean-xcode"
  SIMS=$(mb "$H/Library/Developer/CoreSimulator"); [ "$SIMS" -gt 10240 ] && finding medium storage "iOS Simulators use $((SIMS/1024)) GB - remove unavailable/old runtimes." "clean-xcode"
  OLL=$(mb "$H/.ollama/models"); HF=$(mb "$H/.cache/huggingface"); LMS=$(mb "$H/.lmstudio/models")
  [ $((OLL + HF + LMS)) -gt 20480 ] && finding medium storage "Local AI models take $(((OLL + HF + LMS)/1024)) GB. Remove models you no longer use (ollama rm / LM Studio)." "guide:llm-models"
  BK=$(mb "$H/Library/Application Support/MobileSync/Backup"); [ "$BK" -gt 10240 ] && finding medium storage "iPhone/iPad backups use $((BK/1024)) GB - manage in Finder > device > Manage Backups (keep the newest)." "guide:ios-backups"
  TR=$(mb "$H/.Trash"); [ "$TR" -gt 2048 ] && finding low storage "Trash holds $((TR/1024)) GB." "empty-trash"
  CA=$(mb "$H/Library/Caches"); [ "$CA" -gt 5120 ] && finding low storage "User caches are $((CA/1024)) GB. Deleting a few large per-app caches is safe (they rebuild); wiping all of them only slows the next launches." "clean-user-caches"
  if [ -d "$H/Library/Containers/com.docker.docker" ]; then
    DK=$(mb "$H/Library/Containers/com.docker.docker/Data/vms"); [ "$DK" -gt 20480 ] && finding medium storage "Docker Desktop disk image is $((DK/1024)) GB. Prune unused images/build cache (docker system df to see)." "clean-docker"
  fi
  # Unreadable folders mean Terminal lacks Full Disk Access -> sizes are undercounted
  if ! ls "$H/Library/Containers/com.apple.mail" >/dev/null 2>&1 && [ -d "$H/Library/Containers/com.apple.mail" ]; then
    skipped "Mail/Messages sizes (Terminal needs Full Disk Access in System Settings > Privacy & Security)"
  fi
  if [ "$DEEP" -eq 1 ]; then
    echo "Largest folders in home (MB):"
    du -xmd1 "$H" 2>/dev/null | sort -rn | head -15 | sed 's/^/  /'
    echo "Largest folders in ~/Library (MB):"
    du -xmd1 "$H/Library" 2>/dev/null | sort -rn | head -12 | sed 's/^/  /'
    echo "Files over 2 GB:"
    find "$H" -xdev -type f -size +2G 2>/dev/null | head -20 | sed 's/^/  /'
  fi
else
  skipped "folder sizes (--quick)"
fi

# ------------------------------------------------------------------ Startup / background
echo "Login & background items:"
LOGIN_APPS=$(osascript -e 'tell application "System Events" to get the name of every login item' 2>/dev/null)
echo "  Open at login: ${LOGIN_APPS:-none/unknown}"
for d in "$REAL_HOME/Library/LaunchAgents" "/Library/LaunchAgents" "/Library/LaunchDaemons"; do
  if [ -d "$d" ]; then
    items=$(ls "$d" 2>/dev/null | grep -v '^com\.apple\.' | sed 's/\.plist$//' | tr '\n' ',' | sed 's/,$//')
    cnt=$(ls "$d" 2>/dev/null | grep -vc '^com\.apple\.')
    echo "  $d ($cnt): $items"
  fi
done
THIRD=$(( $(ls "$REAL_HOME/Library/LaunchAgents" 2>/dev/null | grep -vc '^com\.apple\.') + $(ls /Library/LaunchAgents 2>/dev/null | grep -vc '^com\.apple\.') + $(ls /Library/LaunchDaemons 2>/dev/null | grep -vc '^com\.apple\.') ))
[ "$THIRD" -gt 15 ] && finding medium startup "$THIRD third-party launch agents/daemons. Many are updaters and helpers that run all the time; review in System Settings > General > Login Items & Extensions." "startup-review"
# Common adware family name patterns
ADW=$(ls "$REAL_HOME/Library/LaunchAgents" /Library/LaunchAgents /Library/LaunchDaemons 2>/dev/null | grep -Ei 'mughthesec|pirrit|adload|searchmine|bundlore|shlayer|genieo|vsearch|crossrider|mackeeper|advancedmaccleaner|macsearch|chumsearch' | tr '\n' ' ')
[ -n "$ADW" ] && finding high security "Launch items matching known adware/PUP names: $ADW. Review and remove (Malwarebytes for Mac free scan is a good second opinion)." "guide:adware"
PROFILES=$(profiles list 2>/dev/null | grep -c 'attribute')
[ "$(num "$PROFILES")" -gt 0 ] && echo "  Configuration profiles installed: $PROFILES (check System Settings > Privacy & Security > Profiles - unexpected ones can be adware, expected ones mean the Mac is managed)"
if [ "$IS_ROOT" -eq 1 ]; then
  BTM=$(sfltool dumpbtm 2>/dev/null)
  BTM_ENABLED=$(echo "$BTM" | grep -c 'enabled')
  echo "  Background Task Management entries marked enabled: $BTM_ENABLED (full dump: sudo sfltool dumpbtm)"
else
  skipped "background-items inventory (sfltool dumpbtm needs sudo)"
fi

# ------------------------------------------------------------------ Spotlight / indexing
MDS=$(mdutil -s / 2>/dev/null | tail -1 | sed 's/^ *//')
MDS_CPU=$(ps -axo %cpu=,comm= 2>/dev/null | awk '/mds_stores|mdworker|corespotlightd|mds$/{s+=$1} END{printf "%d", s}')
echo "Spotlight: $MDS | indexing CPU now: ${MDS_CPU}%"
[ "$MDS_CPU" -gt 80 ] && finding low spotlight "Spotlight is indexing hard right now (${MDS_CPU}% CPU). Normal for hours after an update or migration - leave it plugged in. If it never stops, update macOS, restart, then rebuild the index." "spotlight-rebuild"

# ------------------------------------------------------------------ Power / battery / thermals
echo "Power:"
pmset -g 2>/dev/null | grep -Ei 'lowpowermode|powermode|powernap|displaysleep|^ sleep|hibernatemode|standby' | sed 's/^ */  /'
pmset -g batt 2>/dev/null | sed -n '1,2p' | sed 's/^/  /'
ASSERT=$(pmset -g assertions 2>/dev/null | grep -E 'PreventUserIdleSystemSleep|PreventUserIdleDisplaySleep' | grep -v ' 0$' | head -3)
[ -n "$ASSERT" ] && echo "  Sleep-preventing assertions: $(echo "$ASSERT" | tr '\n' ';')"
if [ "$IS_LAPTOP" -eq 1 ]; then
  PWR=$(system_profiler SPPowerDataType 2>/dev/null)
  CYCLES=$(echo "$PWR" | awk -F': ' '/Cycle Count/{print $2; exit}')
  COND=$(echo "$PWR" | awk -F': ' '/Condition/{print $2; exit}')
  MAXCAP=$(echo "$PWR" | awk -F': ' '/Maximum Capacity/{gsub("%","",$2); print $2; exit}')
  echo "  Battery: cycles ${CYCLES:-?} | condition ${COND:-?} | max capacity ${MAXCAP:-?}%"
  [ "$(num "$MAXCAP")" -gt 0 ] && [ "$(num "$MAXCAP")" -lt 80 ] && finding medium battery "Battery is at ${MAXCAP}% of original capacity (${COND}). Short battery life is mostly wear - Apple service replaces it." "guide:battery"
fi
THERM=$(pmset -g therm 2>/dev/null | grep -Ei 'CPU_Speed_Limit|thermal warning|performance warning' | tr '\n' ' ')
[ -n "$THERM" ] && echo "  Thermal: $THERM"
SPEEDLIM=$(pmset -g therm 2>/dev/null | awk -F'= ' '/CPU_Speed_Limit/{print $2}')
[ -n "$SPEEDLIM" ] && [ "$(num "$SPEEDLIM")" -lt 100 ] && finding high thermal "CPU is being thermally limited to ${SPEEDLIM}% right now. Fix cooling first (vents, surface, dust on Intel Macs)." "guide:thermals"
KT=$(ps -axo %cpu=,comm= 2>/dev/null | awk '$2=="kernel_task"{printf "%d", $1}')
[ "$(num "$KT")" -gt 150 ] && finding medium thermal "kernel_task is using ${KT}% CPU - that is macOS throttling to cool down (never kill it). Reduce heat/load; on Intel Macs an SMC reset can help if the Mac is not actually hot." "guide:thermals"
if [ "$IS_ROOT" -eq 1 ] && [ "$CHIP_FAMILY" = "apple-silicon" ]; then
  TP=$(powermetrics --samplers thermal -n 1 -i 500 2>/dev/null | awk -F': ' '/pressure level/{print $2; exit}')
  echo "  Thermal pressure: ${TP:-unknown}"
  case "$TP" in Heavy|Critical|Trapping|Sleeping) finding high thermal "Thermal pressure is $TP - the Mac is throttling." "guide:thermals" ;; esac
fi

# ------------------------------------------------------------------ Apps: Rosetta / updates
if [ "$CHIP_FAMILY" = "apple-silicon" ] && [ "$QUICK" -eq 0 ]; then
  INTEL_APPS=""
  for app in /Applications/*.app "$REAL_HOME"/Applications/*.app; do
    [ -d "$app" ] || continue
    exe=$(defaults read "$app/Contents/Info" CFBundleExecutable 2>/dev/null)
    bin="$app/Contents/MacOS/$exe"
    [ -f "$bin" ] || continue
    archs=$(lipo -archs "$bin" 2>/dev/null)
    case "$archs" in *arm64*) ;; "") ;; *) INTEL_APPS="$INTEL_APPS$(basename "$app" .app), " ;; esac
  done
  if [ -n "$INTEL_APPS" ]; then
    echo "Intel-only apps (run through Rosetta): ${INTEL_APPS%, }"
    finding medium apps "Intel-only apps run translated (slower, more battery) and Rosetta is being phased out after macOS 27: ${INTEL_APPS%, }. Update to Apple-silicon versions or find replacements." "research:native-apps"
  fi
  [ -d /usr/local/Homebrew ] && [ ! -d /opt/homebrew ] && finding medium apps "Homebrew is the Intel install in /usr/local. Reinstalling it natively in /opt/homebrew makes every CLI tool faster." "guide:native-homebrew"
fi
UPD_FILE="$STATE_DIR/softwareupdate-cache.txt"
if [ "$QUICK" -eq 0 ]; then
  # softwareupdate can be slow; cap it at ~40 s
  ( softwareupdate -l > "$UPD_FILE" 2>&1 ) & SUP=$!
  i=0; while kill -0 $SUP 2>/dev/null && [ $i -lt 40 ]; do sleep 1; i=$((i+1)); done
  kill $SUP 2>/dev/null
  PENDING=$(grep -E '^\* Label:' "$UPD_FILE" 2>/dev/null | sed 's/\* Label: //' | tr '\n' ';')
  echo "Pending Apple updates: ${PENDING:-none found}"
  [ -n "$PENDING" ] && finding medium os "macOS updates are pending: $PENDING Many 'my Mac got slow' bugs (Spotlight, WindowServer) are fixed in point releases." "guide:update-macos"
fi

# ------------------------------------------------------------------ Findings
echo ""
echo "--- FINDINGS (most important first) ---"
if [ -s "$FIND_FILE" ]; then
  for sev in high medium low info; do
    grep "^$sev|" "$FIND_FILE" | while IFS='|' read -r s area msg action; do
      up=$(echo "$s" | tr '[:lower:]' '[:upper:]')
      if [ -n "$action" ]; then echo "[$up] ($area) $msg  -> $action"; else echo "[$up] ($area) $msg"; fi
    done
  done
else
  echo "No problems detected by heuristics."
fi
if [ -s "$SKIP_FILE" ]; then
  echo ""
  echo "Skipped: $(tr '\n' ';' < "$SKIP_FILE")  (re-run with sudo or grant Full Disk Access for these)"
fi
echo ""
echo "Report saved: $OUT | scan took $(( $(date +%s) - START_TS ))s"
} 2>/dev/null | tee "$OUT"
