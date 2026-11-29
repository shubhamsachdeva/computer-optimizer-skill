#!/bin/bash
# computer-optimizer / macOS undo.  PREVIEW BY DEFAULT.
#   bash undo.sh --list
#   bash undo.sh --id 1a2b3c4d [--apply]
#   bash undo.sh --last 3 [--apply]
#   bash undo.sh --all [--apply]
# pmset / sysctl / launch-daemon entries need sudo:  sudo bash undo.sh --id ... --apply

APPLY=0; LIST=0; IDS=""; LAST=0; ALL=0
while [ $# -gt 0 ]; do
  case "$1" in
    --apply) APPLY=1 ;;
    --list|-l) LIST=1 ;;
    --id) shift; IDS="$IDS $(echo "$1" | tr ',' ' ')" ;;
    --last) shift; LAST="$1" ;;
    --all) ALL=1 ;;
  esac
  shift
done

REAL_USER="${SUDO_USER:-$USER}"
if [ -n "$SUDO_USER" ]; then REAL_HOME=$(eval echo "~$SUDO_USER"); else REAL_HOME="$HOME"; fi
IS_ROOT=0; [ "$(id -u)" -eq 0 ] && IS_ROOT=1
LEDGER="$REAL_HOME/Library/Application Support/ComputerOptimizer/ledger.tsv"
MODE="PREVIEW"; [ "$APPLY" -eq 1 ] && MODE="APPLY"
as_user() { if [ "$IS_ROOT" -eq 1 ] && [ -n "$SUDO_USER" ]; then sudo -u "$SUDO_USER" "$@"; else "$@"; fi; }

[ -f "$LEDGER" ] || { echo "No ledger at $LEDGER - nothing has been changed by optimize.sh."; exit 0; }

UNDONE=$(awk -F'\t' '$3=="undo"{print $4}' "$LEDGER")
is_undone() { echo "$UNDONE" | grep -qx "$1"; }

if [ "$LIST" -eq 1 ] || { [ -z "$IDS" ] && [ "$LAST" -eq 0 ] && [ "$ALL" -eq 0 ]; }; then
  echo "Change ledger ($LEDGER):"
  awk -F'\t' '$3!="undo"' "$LEDGER" | while IFS="$(printf '\t')" read -r id t act rev typ f1 f2 f3 f4 f5; do
    if is_undone "$id"; then st=undone; elif [ "$rev" = "1" ]; then st=active; else st=permanent; fi
    printf '  %s  %s  %-22s %-9s %s %s %s\n' "$id" "$t" "$act" "$st" "$typ" "$f1" "$f2"
  done
  echo; echo "Use --id <id>, --last N or --all (add --apply to actually undo)."
  exit 0
fi

# Select active reversible entries, newest first
SEL=$(awk -F'\t' '$3!="undo" && $4=="1"' "$LEDGER" | while IFS= read -r line; do
  id=$(echo "$line" | cut -f1); is_undone "$id" || echo "$line"; done)
if [ -n "$IDS" ]; then
  SEL=$(echo "$SEL" | while IFS= read -r line; do id=$(echo "$line" | cut -f1); for w in $IDS; do [ "$w" = "$id" ] && echo "$line"; done; done)
elif [ "$LAST" -gt 0 ]; then
  SEL=$(echo "$SEL" | tail -n "$LAST")
fi
SEL=$(echo "$SEL" | awk '{a[NR]=$0} END{for(i=NR;i>0;i--) if (a[i]!="") print a[i]}')
[ -n "$SEL" ] || { echo "Nothing to undo for that selection."; exit 0; }

DOCK=0
echo "$SEL" | while IFS="$(printf '\t')" read -r id t act rev typ f1 f2 f3 f4 f5; do
  ok=1
  case "$typ" in
    defaults) # f1 domain f2 key f3 existed f4 oldtype f5 oldvalue
      if [ "$f3" = "1" ]; then
        case "$f4" in boolean) ty=bool; v=$( [ "$f5" = "1" ] && echo true || echo false ) ;; integer) ty=int; v="$f5" ;; float) ty=float; v="$f5" ;; *) ty=string; v="$f5" ;; esac
        echo "[$MODE] $id: defaults write $f1 $f2 -$ty $v"
        [ "$APPLY" -eq 1 ] && { as_user defaults write "$f1" "$f2" "-$ty" "$v" || ok=0; }
      else
        echo "[$MODE] $id: defaults delete $f1 $f2 (was unset)"
        [ "$APPLY" -eq 1 ] && { as_user defaults delete "$f1" "$f2" 2>/dev/null || true; }
      fi
      [ "$f1" = "com.apple.dock" ] && [ "$APPLY" -eq 1 ] && as_user killall Dock 2>/dev/null ;;
    pmset) # f1 scope f2 key f3 old
      if [ "$IS_ROOT" -ne 1 ]; then echo "[SKIPPED] $id needs sudo (pmset $f1 $f2 $f3)"; continue; fi
      echo "[$MODE] $id: pmset $f1 $f2 $f3"
      [ "$APPLY" -eq 1 ] && { pmset "$f1" "$f2" "$f3" || ok=0; } ;;
    sysctl) # f1 name f2 old
      if [ "$IS_ROOT" -ne 1 ]; then echo "[SKIPPED] $id needs sudo (sysctl $f1=$f2)"; continue; fi
      echo "[$MODE] $id: sysctl -w $f1=$f2"
      [ "$APPLY" -eq 1 ] && { sysctl -w "$f1=$f2" >/dev/null || ok=0; } ;;
    launchagent) # f1 original path f2 quarantine path f3 domain f4 label
      case "$f1" in "$REAL_HOME"/*) ;; *) if [ "$IS_ROOT" -ne 1 ]; then echo "[SKIPPED] $id needs sudo ($f1)"; continue; fi ;; esac
      echo "[$MODE] $id: move $f2 back to $f1 and launchctl bootstrap $f3"
      if [ "$APPLY" -eq 1 ]; then
        mv "$f2" "$f1" || ok=0
        launchctl bootstrap "$f3" "$f1" 2>/dev/null || as_user launchctl bootstrap "$f3" "$f1" 2>/dev/null || true
      fi ;;
    cmd) # f1 command (user scope unless it needs root)
      echo "[$MODE] $id: $f1"
      [ "$APPLY" -eq 1 ] && { eval "$f1" || ok=0; } ;;
    *) echo "[SKIPPED] $id: type '$typ' has no automatic undo"; continue ;;
  esac
  if [ "$APPLY" -eq 1 ] && [ "$ok" -eq 1 ]; then
    printf '%s\t%s\tundo\t%s\n' "u$(date +%s)" "$(date +%Y-%m-%dT%H:%M:%S)" "$id" >> "$LEDGER"
  fi
done
[ "$APPLY" -eq 0 ] && echo "Preview only. Add --apply to undo."
exit 0
