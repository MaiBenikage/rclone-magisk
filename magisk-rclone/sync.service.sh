#!/system/bin/sh
# Runs the rclone sync/copy lines in conf/sync and conf/copy every 3 minutes.
# Started by rclone-start; stop it by deleting $RCLONESYNC_PID (rclone-kill-all does this).

set -a && . "${RCLONEDIR:-/data/adb/modules/rclone}/env" && set +a
. "$RCLONEDIR/rc.lib.sh"
# Bail out instead of running against rclone's default config if env didn't load
[ -n "$RCLONE_CONFIG" ] || exit 1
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
    # eval so "quoted paths/with spaces" work (the file is root-only, like a script).
    # Refuse lines that could run code: $(...), backticks, or ; separators.
    case "$_line" in *'$('*|*'`'*|*';'*) echo "Error: refusing line with command substitution: $_line" >>"$_log"; continue ;; esac
    eval "set -- $_line" 2>/dev/null || { echo "Error: cannot parse line: $_line" >>"$_log"; continue; }
    [ "$#" -eq 0 ] && continue
    run_nice "$RCLONE_BIN" --config "$RCLONE_CONFIG" "$_mode" "$@" >>"$_log" 2>&1 </dev/null \
      || echo "Error: rclone $_mode failed for arguments: $_line" >>"$_log"
    TASK_COUNT=$((TASK_COUNT + 1))
  done <"$_conf"
  set +f
}

sync_all() {
  # Never overlap with a previous cycle: two rclone syncs to the same
  # destination can delete/upload over each other.
  _slock="$RCLONE_RUN_DIR/sync.lock"
  if ! mkdir "$_slock" 2>/dev/null; then
    if pid_is "$_slock/pid" "sync.service.sh"; then
      echo "Previous sync still running, skipping this cycle" >>"$SYNC_LOG"
      TASK_COUNT=1   # not "no tasks"
      return 0
    fi
    rm -rf "$_slock"   # stale lock from a killed run (holds a pid file: rmdir can't remove it)
    mkdir "$_slock" 2>/dev/null || return 0
  fi
  echo $$ >"$_slock/pid"
  TASK_COUNT=0
  unset RCLONE_RC
  run_list sync "$RCLONESYNC_CONF" "$SYNC_LOG"
  run_list copy "$RCLONECOPY_CONF" "$COPY_LOG"
  rm -rf "$_slock"
}

echo $$ >"$RCLONESYNC_PID"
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