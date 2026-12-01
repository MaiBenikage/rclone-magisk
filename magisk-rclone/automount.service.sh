#!/system/bin/sh
# Keeps every remote in rclone.conf mounted at /mnt/rclone-<remote> (+ /sdcard/<remote>).
# - New remotes (e.g. created in the Web GUI) are mounted within one interval.
# - Dead mounts ("Transport endpoint is not connected") are remounted.
# - Mounts whose remote was deleted from the config are unmounted.
# - If the rclone server died, it is restarted and everything is remounted.
# Stop it by deleting $RCLONEAUTO_PID (rclone-kill-all does this).

set -a && . "${RCLONEDIR:-/data/adb/modules/rclone}/env" && set +a
. "$RCLONEDIR/rc.lib.sh"
# Bail out instead of running against rclone's default config if env didn't load
[ -n "$RCLONE_CONFIG" ] || exit 1
num() { case "$1" in ''|*[!0-9]*) echo 0 ;; *) echo "$1" ;; esac; }
INTERVAL=$(num "${RCLONE_AUTOMOUNT_INTERVAL:-60}"); [ "$INTERVAL" -lt 10 ] && INTERVAL=60
RETRY_AFTER=$(num "${RCLONE_AUTOMOUNT_RETRY:-600}")   # back off this long after a failed mount
LOG=$(logpath automount.log)
FAILDIR="$RCLONE_RUN_DIR/automount-failed"
mkdir -p "$FAILDIR"
unset RCLONE_RC
NL='
'

L() { [ "$LOG" != /dev/null ] && echo "$(date '+%F %T') $1" >>"$LOG"; log -t Magisk "[rclone] $1"; }

is_mounted() { grep -qF " $1 fuse.rclone " /proc/mounts; }
is_alive() { stat "$1" >/dev/null 2>&1; }

check_once() {
  # Cheap check every round (process exists); full RC ping every 10th round
  ROUND=$((ROUND + 1))
  reload_switches
  LOG=$(logpath automount.log)
  if [ "$RCLONE_LOGS" = "false" ]; then
    # Logs off: empty whatever is still being written (e.g. by the running server)
    for f in "$RCLONE_LOG_DIR"/*.log; do [ -s "$f" ] && : >"$f"; done
  fi
  if ! pid_is "$RCLONE_RCD_PID" "rclone.* gui " || { [ $((ROUND % 10)) -eq 0 ] && ! rc_alive; }; then
    L "rclone server not answering, (re)starting it"
    rcd_start >>"$LOG" 2>&1 || return 0
  fi
  [ -f "$RCLONE_CONFIG" ] || return 0
  # If the remote list can't be read (config mid-write, wrong password...), do nothing
  REMOTES=$(list_remotes 2>>"$LOG") || { L "could not read remotes, skipping this round"; return 0; }
  NOW=$(date +%s)

  OLDIFS=$IFS; IFS=$NL
  for remote in $REMOTES; do
    IFS=$OLDIFS
    case "$remote" in *" "*|*"	"*|*/*) continue ;; esac
    is_disabled "$remote" && continue
    MNT="/mnt/rclone-$remote"
    if is_mounted "$MNT" && is_alive "$MNT"; then
      # Also make sure /sdcard/<remote> is there (it can't be added before the first unlock)
      BOUND=1
      for B in $(bind_targets "$remote"); do is_mounted "$B" || BOUND=0; done
      if [ "$BOUND" = 1 ] || [ ! -d /data/media/0/Android ]; then
        rm -f "$FAILDIR/$remote"
        continue
      fi
    fi
    if [ -f "$FAILDIR/$remote" ]; then
      LAST=$(num "$(cat "$FAILDIR/$remote")")
      [ $((NOW - LAST)) -lt "$RETRY_AFTER" ] && continue
    fi
    L "mounting $remote => $MNT => /sdcard/$remote"
    /vendor/bin/rclone-mount "$remote" >>"$LOG" 2>&1
    case $? in
      0) rm -f "$FAILDIR/$remote" ;;
      4) echo "$NOW" >"$FAILDIR/$remote" ;;     # /sdcard/<remote> is a real folder: check again later
      *) L "mount failed: $remote (retry in ${RETRY_AFTER}s)"; echo "$NOW" >"$FAILDIR/$remote" ;;
    esac
  done
  IFS=$OLDIFS

  # Periodic media rescans (opt-in via RCLONE_MEDIA_SCAN + RCLONE_MEDIA_SCAN_INTERVAL)
  SCAN_EVERY=$(num "$RCLONE_MEDIA_SCAN_INTERVAL")
  if [ "$SCAN_EVERY" -gt 0 ] && [ -n "$RCLONE_MEDIA_SCAN" ]; then
    for remote in $RCLONE_MEDIA_SCAN; do
      LAST=$(num "$(cat "$RCLONE_LOG_DIR/.mediascan-$remote.last" 2>/dev/null)")
      if [ $((NOW - LAST)) -ge $((SCAN_EVERY * 60)) ] && ! is_disabled "$remote" && is_mounted "/mnt/rclone-$remote"; then
        nohup /vendor/bin/rclone-mediascan "$remote" </dev/null >>"$(logpath mediascan.log)" 2>&1 &
      fi
    done
  fi

  # Unmount mounts whose remote was deleted from the config or switched off
  awk '$3 == "fuse.rclone" && index($2, "/mnt/rclone-") == 1 { print $2 }' /proc/mounts | sort -u |
  while read -r MNT; do
    NAME=${MNT#/mnt/rclone-}
    if is_disabled "$NAME"; then
      L "remote $NAME is switched off, unmounting"
    elif printf '%s\n' "$REMOTES" | grep -Fqx -- "$NAME"; then
      continue
    else
      L "remote $NAME was removed from config, unmounting"
    fi
    unmount_remote "$NAME"
    rm -f "$FAILDIR/$NAME"
  done

  for f in "$RCLONE_LOG_DIR"/*.log; do
    trim_log "$f"
  done
}

: >"$LOG"
ROUND=0
rc_load_creds
echo $$ >"$RCLONEAUTO_PID"
L "automount started (every ${INTERVAL}s)"
while [ -f "$RCLONEAUTO_PID" ]; do
  check_once
  # Switches reloaded by check_once: honour interval changes and a turned-off watcher
  [ "$RCLONE_AUTOMOUNT" = "false" ] && break
  INTERVAL=$(num "${RCLONE_AUTOMOUNT_INTERVAL:-60}"); [ "$INTERVAL" -lt 10 ] && INTERVAL=60
  sleep "$INTERVAL"
done
rm -f "$RCLONEAUTO_PID"
L "automount stopped"
