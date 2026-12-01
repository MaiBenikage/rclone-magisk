#!/system/bin/sh
# Runs the rclone sync/copy lines in conf/sync and conf/copy every 3 minutes.
# Started by rclone-start; stop it by deleting $RCLONESYNC_PID (rclone-kill-all does this).

. "$RCLONEDIR/rc.lib.sh"
RCLONE_BIN=${RCLONE_BIN:-/vendor/bin/rclone}
TASK_COUNT=0

run_list() {
  _mode=$1; _conf=$2; _log=$3
  [ -f "$_conf" ] || return 0
  set -f
  while IFS= read -r _line || [ -n "$_line" ]; do
    # Strip CR (Windows line endings) and leading whitespace, then skip blanks and comments
    _line=$(printf '%s' "$_line" | tr -d '\r' | sed 's/^[[:space:]]*//')
    case "$_line" in ""|"#"*) continue ;; esac
    # eval so "quoted paths/with spaces" work (the file is root-only, like a script)
    eval "set -- $_line" 2>/dev/null || { echo "Error: cannot parse line: $_line" >>"$_log"; continue; }
    [ "$#" -eq 0 ] && continue
    nice -n 19 ionice -c3 "$RCLONE_BIN" --config "$RCLONE_CONFIG" "$_mode" "$@" >>"$_log" 2>&1 </dev/null \
      || echo "Error: rclone $_mode failed for arguments: $_line" >>"$_log"
    TASK_COUNT=$((TASK_COUNT + 1))
  done <"$_conf"
  set +f
}

sync_all() {
  TASK_COUNT=0
  unset RCLONE_RC
  run_list sync "$RCLONESYNC_CONF" "$SYNC_LOG"
  run_list copy "$RCLONECOPY_CONF" "$COPY_LOG"
}

while [ -f "$RCLONESYNC_PID" ]; do
  reload_switches
  SYNC_LOG=$(logpath rclone_sync.log)
  COPY_LOG=$(logpath rclone_copy.log)
  # flush both logs, then this cycle appends fresh output
  [ "$SYNC_LOG" != /dev/null ] && : >"$SYNC_LOG"
  [ "$COPY_LOG" != /dev/null ] && : >"$COPY_LOG"
  sync_all
  # No tasks yet: keep checking, so tasks added later run without a reboot
  [ "$TASK_COUNT" -eq 0 ] && echo "No sync or copy tasks in $RCLONESYNC_CONF or $RCLONECOPY_CONF." >>"$SYNC_LOG"
  sleep 180
done